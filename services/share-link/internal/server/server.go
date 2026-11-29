package server

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"html/template"
	"log/slog"
	"net/http"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"sync"
	"sync/atomic"
	"time"
	"unicode/utf8"

	"olt-social/share-link/internal/heartbeat"
	"olt-social/share-link/internal/page"
	"olt-social/share-link/internal/stats"
	"olt-social/share-link/internal/store"
)

const (
	routeAssetLinks = "assetlinks"
	routeAASA       = "apple_app_site_association"
	routePage       = "page"
	routeImage      = "image"
	routeAvatar     = "avatar"
	routeOpen       = "open"
	routeDownload   = "download"
	routeOther      = "other"

	staleSettings  = 10 * time.Minute
	settingsRetry  = 5 * time.Second
	imageSlots     = 16
	descriptionMax = 200
)

var (
	codePattern   = regexp.MustCompile(`^[A-Za-z0-9]{10}$`)
	handlePattern = regexp.MustCompile(`^[a-z0-9_]{3,30}$`)
	schemePattern = regexp.MustCompile(`^[a-z][a-z0-9+.-]{1,30}$`)
	stockPattern  = regexp.MustCompile(`^[A-Z][A-Z0-9]{1,11}$`)
	botPattern    = regexp.MustCompile(`(?i)bot|crawl|spider|slurp|preview|facebookexternalhit|whatsapp|telegram|discord|slack|skype|line/|embedly|pinterest|vkshare|curl|wget|python|go-http-client|okhttp|headless|lighthouse`)
)

var downloadEvents = map[string]stats.Event{
	"android": stats.Android,
	"ios":     stats.IOS,
	"windows": stats.Windows,
	"mac":     stats.Mac,
}

type Source interface {
	Settings(ctx context.Context) (store.Settings, error)
	Preview(ctx context.Context, code string) (store.Preview, error)
	ProfilePreview(ctx context.Context, handle string) (store.ProfilePreview, error)
	PostImage(ctx context.Context, path string, width int, limit int64) (store.Blob, error)
	Avatar(ctx context.Context, path string, limit int64) (store.Blob, error)
}

type Options struct {
	Log              *slog.Logger
	Source           Source
	ConfigTTL        time.Duration
	PreviewTTL       time.Duration
	PreviewCacheSize int
	MaxImageBytes    int64
	ImageWidth       int
	RequestTimeout   time.Duration
	Stats            *stats.Tracker
	Now              func() time.Time
}

type cached[T any] struct {
	value T
	at    time.Time
}

type cache[T any] struct {
	mu      sync.Mutex
	entries map[string]cached[T]
}

func (c *cache[T]) get(key string, now time.Time, ttl time.Duration) (T, bool) {
	c.mu.Lock()
	defer c.mu.Unlock()
	entry, ok := c.entries[key]
	if !ok || now.Sub(entry.at) >= ttl {
		var zero T
		return zero, false
	}
	return entry.value, true
}

func (c *cache[T]) put(key string, value T, now time.Time, ttl time.Duration, size int) {
	c.mu.Lock()
	defer c.mu.Unlock()
	if c.entries == nil {
		c.entries = map[string]cached[T]{}
	}
	if len(c.entries) >= size {
		for k, entry := range c.entries {
			if now.Sub(entry.at) >= ttl {
				delete(c.entries, k)
			}
		}
		for k := range c.entries {
			if len(c.entries) < size/2+1 {
				break
			}
			delete(c.entries, k)
		}
	}
	c.entries[key] = cached[T]{value: value, at: now}
}

func (c *cache[T]) size() int {
	c.mu.Lock()
	defer c.mu.Unlock()
	return len(c.entries)
}

type target struct {
	profile bool
	id      string
	path    string
}

type Server struct {
	opts Options
	csp  string

	settingsMu       sync.Mutex
	settings         store.Settings
	settingsAt       time.Time
	settingsFailedAt time.Time
	settingsFlight   *flight[store.Settings]

	previews       cache[store.Preview]
	profiles       cache[store.ProfilePreview]
	previewFlights group[store.Preview]
	profileFlights group[store.ProfilePreview]

	images chan struct{}

	statsMu  sync.Mutex
	requests map[[2]string]uint64
	failures atomic.Int64
}

func New(opts Options) *Server {
	if opts.Now == nil {
		opts.Now = time.Now
	}
	return &Server{
		opts:     opts,
		csp:      page.ContentSecurityPolicy(),
		images:   make(chan struct{}, imageSlots),
		requests: map[[2]string]uint64{},
	}
}

type recorder struct {
	http.ResponseWriter
	status int
}

func (r *recorder) WriteHeader(status int) {
	r.status = status
	r.ResponseWriter.WriteHeader(status)
}

func (s *Server) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	rec := &recorder{ResponseWriter: w, status: http.StatusOK}
	route := s.route(rec, r)
	s.count(route, rec.status)
}

func (s *Server) route(w *recorder, r *http.Request) string {
	w.Header().Set("X-Content-Type-Options", "nosniff")
	w.Header().Set("Referrer-Policy", "no-referrer")
	ctx, cancel := context.WithTimeout(r.Context(), s.opts.RequestTimeout)
	defer cancel()
	t, sub, linked := parseTarget(r.URL.Path)
	if linked && sub == "open" {
		if r.Method != http.MethodPost {
			w.Header().Set("Allow", "POST")
			http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
			return routeOther
		}
		s.open(ctx, w, t)
		return routeOpen
	}
	if r.Method != http.MethodGet && r.Method != http.MethodHead {
		w.Header().Set("Allow", "GET, HEAD")
		http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
		return routeOther
	}
	switch path := r.URL.Path; {
	case path == "/.well-known/assetlinks.json":
		s.assetLinks(ctx, w)
		return routeAssetLinks
	case path == "/.well-known/apple-app-site-association":
		s.appleAssociation(ctx, w)
		return routeAASA
	case linked && t.profile:
		switch sub {
		case "":
			s.profilePage(ctx, w, r, t.id)
			return routePage
		case "avatar":
			s.profileAvatar(ctx, w, t.id)
			return routeAvatar
		}
		if kind, ok := strings.CutPrefix(sub, "get/"); ok {
			s.download(ctx, w, r, t, kind)
			return routeDownload
		}
	case linked:
		switch sub {
		case "":
			s.page(ctx, w, r, t.id)
			return routePage
		case "image", "quote-image":
			s.image(ctx, w, t.id, sub)
			return routeImage
		case "avatar", "quote-avatar":
			s.image(ctx, w, t.id, sub)
			return routeAvatar
		}
		if kind, ok := strings.CutPrefix(sub, "get/"); ok {
			s.download(ctx, w, r, t, kind)
			return routeDownload
		}
	}
	http.NotFound(w, r)
	return routeOther
}

func parseTarget(path string) (target, string, bool) {
	switch {
	case strings.HasPrefix(path, "/p/"):
		id, sub, _ := strings.Cut(strings.TrimPrefix(path, "/p/"), "/")
		return target{id: id, path: "/p/" + id}, sub, true
	case strings.HasPrefix(path, "/u/"):
		id, sub, _ := strings.Cut(strings.TrimPrefix(path, "/u/"), "/")
		id = strings.ToLower(id)
		return target{profile: true, id: id, path: "/u/" + id}, sub, true
	}
	return target{}, "", false
}

func (s *Server) loadSettings(ctx context.Context) (store.Settings, error) {
	s.settingsMu.Lock()
	now := s.opts.Now()
	cached := s.settings
	if !s.settingsAt.IsZero() && now.Sub(s.settingsAt) < s.opts.ConfigTTL {
		s.settingsMu.Unlock()
		return cached, nil
	}
	usable := !s.settingsAt.IsZero() && now.Sub(s.settingsAt) < staleSettings
	if usable && (s.settingsFlight != nil || (!s.settingsFailedAt.IsZero() && now.Sub(s.settingsFailedAt) < settingsRetry)) {
		s.settingsMu.Unlock()
		return cached, nil
	}
	f := s.settingsFlight
	if f == nil {
		f = newFlight[store.Settings]()
		s.settingsFlight = f
		go s.refreshSettings(ctx, f, now)
	}
	s.settingsMu.Unlock()
	settings, err := f.wait(ctx)
	if err != nil && usable && ctx.Err() != nil {
		return cached, nil
	}
	return settings, err
}

func (s *Server) refreshSettings(ctx context.Context, f *flight[store.Settings], started time.Time) {
	runCtx, cancel := detach(ctx)
	defer cancel()
	fresh, err := protect(func() (store.Settings, error) { return s.opts.Source.Settings(runCtx) })
	s.settingsMu.Lock()
	if err != nil {
		s.failed(err)
		s.settingsFailedAt = s.opts.Now()
		if !s.settingsAt.IsZero() && started.Sub(s.settingsAt) < staleSettings {
			f.value = s.settings
		} else {
			f.err = err
		}
	} else {
		s.failures.Store(0)
		s.settings, s.settingsAt = fresh, started
		s.settingsFailedAt = time.Time{}
		f.value = fresh
	}
	s.settingsFlight = nil
	s.settingsMu.Unlock()
	close(f.done)
}

func (s *Server) loadPreview(ctx context.Context, code string) (store.Preview, error) {
	return load(ctx, s, &s.previews, &s.previewFlights, code, s.opts.Source.Preview)
}

func (s *Server) loadProfile(ctx context.Context, handle string) (store.ProfilePreview, error) {
	return load(ctx, s, &s.profiles, &s.profileFlights, handle, s.opts.Source.ProfilePreview)
}

func load[T any](ctx context.Context, s *Server, c *cache[T], g *group[T], key string, fetch func(context.Context, string) (T, error)) (T, error) {
	now := s.opts.Now()
	if s.opts.PreviewTTL > 0 {
		if value, ok := c.get(key, now, s.opts.PreviewTTL); ok {
			return value, nil
		}
	}
	return g.do(ctx, key, func(ctx context.Context) (T, error) {
		value, err := fetch(ctx, key)
		if err != nil {
			s.failed(err)
			return value, err
		}
		s.failures.Store(0)
		if s.opts.PreviewTTL > 0 && s.opts.PreviewCacheSize > 0 {
			c.put(key, value, now, s.opts.PreviewTTL, s.opts.PreviewCacheSize)
		}
		return value, nil
	})
}

func (s *Server) failed(err error) {
	if errors.Is(err, store.ErrUnavailable) {
		if s.failures.Add(1) == 3 {
			s.opts.Log.Warn("Database API keeps failing", "error", err)
		}
	}
}

func (s *Server) assetLinks(ctx context.Context, w http.ResponseWriter) {
	settings, err := s.loadSettings(ctx)
	if err != nil {
		unavailable(w)
		return
	}
	if len(settings.Android) == 0 {
		http.Error(w, "not found", http.StatusNotFound)
		return
	}
	type target struct {
		Namespace   string   `json:"namespace"`
		PackageName string   `json:"package_name"`
		Prints      []string `json:"sha256_cert_fingerprints"`
	}
	type statement struct {
		Relation []string `json:"relation"`
		Target   target   `json:"target"`
	}
	out := make([]statement, 0, len(settings.Android))
	for _, app := range settings.Android {
		out = append(out, statement{
			Relation: []string{"delegate_permission/common.handle_all_urls"},
			Target:   target{Namespace: "android_app", PackageName: app.Package, Prints: app.SHA256},
		})
	}
	writeJSON(w, out)
}

func (s *Server) appleAssociation(ctx context.Context, w http.ResponseWriter) {
	settings, err := s.loadSettings(ctx)
	if err != nil {
		unavailable(w)
		return
	}
	if len(settings.IOSAppIDs) == 0 {
		http.Error(w, "not found", http.StatusNotFound)
		return
	}
	type detail struct {
		AppID      string              `json:"appID"`
		AppIDs     []string            `json:"appIDs"`
		Paths      []string            `json:"paths"`
		Components []map[string]string `json:"components"`
	}
	details := make([]detail, 0, len(settings.IOSAppIDs))
	for _, id := range settings.IOSAppIDs {
		details = append(details, detail{
			AppID:      id,
			AppIDs:     []string{id},
			Paths:      []string{"/p/*", "/u/*"},
			Components: []map[string]string{{"/": "/p/*"}, {"/": "/u/*"}},
		})
	}
	writeJSON(w, map[string]any{"applinks": map[string]any{"apps": []string{}, "details": details}})
}

func writeJSON(w http.ResponseWriter, body any) {
	data, err := json.Marshal(body)
	if err != nil {
		http.Error(w, "internal error", http.StatusInternalServerError)
		return
	}
	w.Header().Set("Content-Type", "application/json")
	w.Header().Set("Cache-Control", "public, max-age=300")
	w.Header().Set("Content-Length", strconv.Itoa(len(data)))
	_, _ = w.Write(data)
}

func unavailable(w http.ResponseWriter) {
	w.Header().Set("Retry-After", "10")
	w.Header().Set("Cache-Control", "no-store")
	http.Error(w, "service unavailable", http.StatusServiceUnavailable)
}

func (s *Server) page(ctx context.Context, w http.ResponseWriter, r *http.Request, code string) {
	settings, err := s.loadSettings(ctx)
	if err != nil {
		s.renderUnavailable(w)
		return
	}
	appName := settings.AppName
	if appName == "" {
		appName = "OLT"
	}
	base := page.Data{SiteName: appName, Downloads: downloads(settings)}
	if !settings.Ready || !codePattern.MatchString(code) {
		base.Title = "Tautan tidak tersedia"
		base.Description = base.Title
		base.Heading = base.Title
		base.Message = "Tautan ini tidak dikenal atau sudah tidak aktif."
		s.render(w, http.StatusNotFound, base)
		return
	}
	preview, err := s.loadPreview(ctx, code)
	if err != nil {
		s.renderUnavailable(w)
		return
	}
	if preview.Status != "ok" {
		base.Title = "Postingan tidak tersedia"
		base.Description = base.Title
		base.Heading = base.Title
		base.Message = "Postingan ini mungkin sudah dihapus, disembunyikan, atau tautannya salah."
		s.render(w, http.StatusNotFound, base)
		return
	}
	if r.Method == http.MethodGet {
		if botPattern.MatchString(r.UserAgent()) {
			s.track(code, stats.Preview)
		} else {
			s.track(code, stats.View)
		}
	}
	base.Downloads = tracked(base.Downloads, "/p/"+code)
	link := settings.BaseURL + "/p/" + code
	base.CanonicalURL = link
	if schemePattern.MatchString(settings.AppScheme) {
		base.AppURL = template.URL(settings.AppScheme + "://p/" + code)
	}
	if !preview.Preview {
		base.Title = "Postingan di " + appName
		base.Description = "Buka postingan ini di aplikasi " + appName + "."
		base.Heading = base.Title
		base.Message = "Buka di aplikasi untuk melihat isi postingan ini."
		s.render(w, http.StatusOK, base)
		return
	}
	author := preview.Author
	name := author.DisplayName
	if name == "" {
		name = author.Username
	}
	body := preview.Body
	if preview.Truncated && body != "" {
		body += "…"
	}
	post := &page.Post{
		DisplayName: name,
		Username:    author.Username,
		Initials:    page.Initials(name),
		Body:        page.Segments(body),
		More:        preview.Truncated && body != "",
		Date:        page.Date(preview.CreatedAt),
		Likes:       max(preview.LikeCount, 0),
		Comments:    max(preview.CommentCount, 0),
		Stocks:      stocks(preview.Stocks),
	}
	post.Badge = badge(author)
	if author.AvatarPath != "" {
		post.AvatarURL = "/p/" + code + "/avatar"
	}
	post.Quote = s.quote(code, preview.Quoted)
	switch {
	case preview.Image != nil && preview.Image.Path != "":
		post.ImageURL = "/p/" + code + "/image"
		post.ImageWidth, post.ImageHeight = scaled(preview.Image.Width, preview.Image.Height, s.opts.ImageWidth)
		base.OGImageURL = link + "/image"
		base.OGImageW, base.OGImageH = post.ImageWidth, post.ImageHeight
	case post.Quote != nil && post.Quote.ImageURL != "":
		base.OGImageURL = link + "/quote-image"
		base.OGImageW, base.OGImageH = post.Quote.ImageWidth, post.Quote.ImageHeight
	case post.AvatarURL != "":
		base.OGImageURL = link + "/avatar"
	}
	base.Post = post
	base.Title = name + " di " + appName
	base.Description = describe(preview.Body, author.Username)
	s.render(w, http.StatusOK, base)
}

func profileMissing(base page.Data) page.Data {
	base.Title = "Profil tidak tersedia"
	base.Description = base.Title
	base.Heading = base.Title
	base.Message = "Profil ini tidak ditemukan, sudah tidak aktif, atau belum pernah dibagikan dari aplikasi."
	return base
}

func (s *Server) profilePage(ctx context.Context, w http.ResponseWriter, r *http.Request, handle string) {
	settings, err := s.loadSettings(ctx)
	if err != nil {
		s.renderUnavailable(w)
		return
	}
	appName := settings.AppName
	if appName == "" {
		appName = "OLT"
	}
	base := page.Data{SiteName: appName, Downloads: downloads(settings)}
	if !settings.Ready || !handlePattern.MatchString(handle) {
		s.render(w, http.StatusNotFound, profileMissing(base))
		return
	}
	preview, err := s.loadProfile(ctx, handle)
	if err != nil {
		s.renderUnavailable(w)
		return
	}
	if preview.Status != "ok" {
		s.render(w, http.StatusNotFound, profileMissing(base))
		return
	}
	t := target{profile: true, id: handle, path: "/u/" + handle}
	if r.Method == http.MethodGet {
		if botPattern.MatchString(r.UserAgent()) {
			s.trackTarget(t, stats.Preview)
		} else {
			s.trackTarget(t, stats.View)
		}
	}
	base.Downloads = tracked(base.Downloads, t.path)
	link := settings.BaseURL + t.path
	base.CanonicalURL = link
	if schemePattern.MatchString(settings.AppScheme) {
		base.AppURL = template.URL(settings.AppScheme + "://u/" + handle)
	}
	if !preview.Preview {
		base.Title = "Profil di " + appName
		base.Description = "Buka profil ini di aplikasi " + appName + "."
		base.Heading = base.Title
		base.Message = "Buka di aplikasi untuk melihat profil ini."
		s.render(w, http.StatusOK, base)
		return
	}
	author := preview.Author
	name := author.DisplayName
	if name == "" {
		name = handle
	}
	profile := &page.Profile{
		DisplayName: name,
		Username:    handle,
		Badge:       badge(author),
		Official:    author.Official,
		Initials:    page.Initials(name),
		Bio:         page.Segments(preview.Bio),
		Posts:       page.Count(preview.PostCount),
		Followers:   page.Count(preview.FollowerCount),
		Following:   page.Count(preview.FollowingCount),
		Joined:      page.MonthYear(preview.CreatedAt),
	}
	if author.AvatarPath != "" {
		profile.AvatarURL = t.path + "/avatar"
		base.OGImageURL = link + "/avatar"
	}
	base.Profile = profile
	base.Title = name + " (@" + handle + ") di " + appName
	base.Description = profileDescription(preview.Bio, handle, appName)
	s.render(w, http.StatusOK, base)
}

func profileDescription(bio, handle, appName string) string {
	bio = strings.TrimSpace(bio)
	if bio == "" {
		return "Profil @" + handle + " di " + appName
	}
	if utf8.RuneCountInString(bio) <= descriptionMax {
		return bio
	}
	return strings.TrimSpace(string([]rune(bio)[:descriptionMax-1])) + "…"
}

func (s *Server) profileAvatar(ctx context.Context, w http.ResponseWriter, handle string) {
	settings, err := s.loadSettings(ctx)
	if err != nil {
		unavailable(w)
		return
	}
	if !settings.Ready || !handlePattern.MatchString(handle) {
		http.Error(w, "not found", http.StatusNotFound)
		return
	}
	preview, err := s.loadProfile(ctx, handle)
	if err != nil {
		unavailable(w)
		return
	}
	if preview.Status != "ok" || !preview.Preview || preview.Author.AvatarPath == "" {
		http.Error(w, "not found", http.StatusNotFound)
		return
	}
	s.serveImage(ctx, w, preview.Author.AvatarPath, true)
}

func (s *Server) track(code string, e stats.Event) {
	if s.opts.Stats != nil {
		s.opts.Stats.Add(code, e)
	}
}

func (s *Server) trackTarget(t target, e stats.Event) {
	switch {
	case s.opts.Stats == nil:
	case t.profile:
		s.opts.Stats.AddProfile(t.id, e)
	default:
		s.opts.Stats.Add(t.id, e)
	}
}

func (s *Server) known(ctx context.Context, t target) bool {
	settings, err := s.loadSettings(ctx)
	if err != nil || !settings.Ready {
		return false
	}
	if t.profile {
		if !handlePattern.MatchString(t.id) {
			return false
		}
		preview, err := s.loadProfile(ctx, t.id)
		return err == nil && preview.Status == "ok"
	}
	if !codePattern.MatchString(t.id) {
		return false
	}
	preview, err := s.loadPreview(ctx, t.id)
	return err == nil && preview.Status == "ok"
}

func (s *Server) open(ctx context.Context, w http.ResponseWriter, t target) {
	w.Header().Set("Cache-Control", "no-store")
	if s.known(ctx, t) {
		s.trackTarget(t, stats.Open)
	}
	w.WriteHeader(http.StatusNoContent)
}

func (s *Server) download(ctx context.Context, w http.ResponseWriter, r *http.Request, t target, kind string) {
	event, ok := downloadEvents[kind]
	if !ok {
		http.NotFound(w, r)
		return
	}
	settings, err := s.loadSettings(ctx)
	if err != nil {
		unavailable(w)
		return
	}
	target := ""
	for _, link := range downloads(settings) {
		if link.Kind == kind {
			target = link.URL
		}
	}
	if target == "" {
		http.NotFound(w, r)
		return
	}
	if r.Method == http.MethodGet && !botPattern.MatchString(r.UserAgent()) && s.known(ctx, t) {
		s.trackTarget(t, event)
	}
	w.Header().Set("Cache-Control", "no-store")
	w.Header().Set("Location", target)
	w.WriteHeader(http.StatusFound)
}

func tracked(links []page.Link, prefix string) []page.Link {
	out := make([]page.Link, len(links))
	for i, link := range links {
		link.URL = prefix + "/get/" + link.Kind
		out[i] = link
	}
	return out
}

func badge(author store.Author) string {
	switch {
	case author.Official:
		return "Resmi"
	case author.Verified:
		return "Terverifikasi"
	}
	return ""
}

func (s *Server) quote(code string, quoted *store.Quoted) *page.Quote {
	if quoted == nil {
		return nil
	}
	if !quoted.Available {
		return &page.Quote{}
	}
	author := quoted.Author
	name := author.DisplayName
	if name == "" {
		name = author.Username
	}
	body := quoted.Body
	if quoted.Truncated && body != "" {
		body += "…"
	}
	out := &page.Quote{
		Available:   true,
		DisplayName: name,
		Username:    author.Username,
		Badge:       badge(author),
		Initials:    page.Initials(name),
		Body:        page.Segments(body),
		More:        quoted.Truncated && body != "",
		Date:        page.Date(quoted.CreatedAt),
	}
	if author.AvatarPath != "" {
		out.AvatarURL = "/p/" + code + "/quote-avatar"
	}
	if quoted.Image != nil && quoted.Image.Path != "" {
		out.ImageURL = "/p/" + code + "/quote-image"
		out.ImageWidth, out.ImageHeight = scaled(quoted.Image.Width, quoted.Image.Height, s.opts.ImageWidth)
	}
	return out
}

func (s *Server) renderUnavailable(w http.ResponseWriter) {
	w.Header().Set("Retry-After", "10")
	s.render(w, http.StatusServiceUnavailable, page.Data{
		SiteName:    "Tautan berbagi",
		Title:       "Sedang ada gangguan",
		Description: "Sedang ada gangguan",
		Heading:     "Sedang ada gangguan",
		Message:     "Halaman ini belum bisa dibuka. Coba lagi beberapa saat lagi.",
	})
}

func (s *Server) render(w http.ResponseWriter, status int, data page.Data) {
	body, err := page.Render(data)
	if err != nil {
		s.opts.Log.Error("Failed to render the share page", "error", err)
		http.Error(w, "internal error", http.StatusInternalServerError)
		return
	}
	h := w.Header()
	h.Set("Content-Type", "text/html; charset=utf-8")
	h.Set("Content-Security-Policy", s.csp)
	h.Set("X-Frame-Options", "DENY")
	h.Set("X-Robots-Tag", "noindex, nofollow, noarchive")
	if status == http.StatusOK || status == http.StatusNotFound {
		h.Set("Cache-Control", "public, max-age=60")
	} else {
		h.Set("Cache-Control", "no-store")
	}
	h.Set("Content-Length", strconv.Itoa(len(body)))
	w.WriteHeader(status)
	_, _ = w.Write(body)
}

func imagePath(preview store.Preview, kind string) string {
	switch kind {
	case "avatar":
		return preview.Author.AvatarPath
	case "image":
		if preview.Image != nil {
			return preview.Image.Path
		}
	case "quote-avatar":
		if preview.Quoted != nil && preview.Quoted.Available {
			return preview.Quoted.Author.AvatarPath
		}
	case "quote-image":
		if preview.Quoted != nil && preview.Quoted.Available && preview.Quoted.Image != nil {
			return preview.Quoted.Image.Path
		}
	}
	return ""
}

func (s *Server) image(ctx context.Context, w http.ResponseWriter, code, kind string) {
	avatar := kind == "avatar" || kind == "quote-avatar"
	settings, err := s.loadSettings(ctx)
	if err != nil {
		unavailable(w)
		return
	}
	if !settings.Ready || !codePattern.MatchString(code) {
		http.Error(w, "not found", http.StatusNotFound)
		return
	}
	preview, err := s.loadPreview(ctx, code)
	if err != nil {
		unavailable(w)
		return
	}
	if preview.Status != "ok" || !preview.Preview {
		http.Error(w, "not found", http.StatusNotFound)
		return
	}
	path := imagePath(preview, kind)
	if path == "" {
		http.Error(w, "not found", http.StatusNotFound)
		return
	}
	s.serveImage(ctx, w, path, avatar)
}

func (s *Server) serveImage(ctx context.Context, w http.ResponseWriter, path string, avatar bool) {
	select {
	case s.images <- struct{}{}:
		defer func() { <-s.images }()
	case <-ctx.Done():
		unavailable(w)
		return
	}
	var (
		blob store.Blob
		err  error
	)
	if avatar {
		blob, err = s.opts.Source.Avatar(ctx, path, s.opts.MaxImageBytes)
	} else {
		blob, err = s.opts.Source.PostImage(ctx, path, s.opts.ImageWidth, s.opts.MaxImageBytes)
	}
	switch {
	case errors.Is(err, store.ErrNotFound), errors.Is(err, store.ErrTooLarge):
		http.Error(w, "not found", http.StatusNotFound)
		return
	case err != nil:
		s.opts.Log.Warn("Failed to fetch a share image", "error", err, "avatar", avatar)
		unavailable(w)
		return
	}
	h := w.Header()
	h.Set("Content-Type", blob.ContentType)
	h.Set("Cache-Control", "public, max-age=3600")
	h.Set("Content-Security-Policy", "default-src 'none'; sandbox")
	if blob.ETag != "" {
		h.Set("ETag", blob.ETag)
	}
	h.Set("Content-Length", strconv.Itoa(len(blob.Data)))
	_, _ = w.Write(blob.Data)
}

func downloads(settings store.Settings) []page.Link {
	var links []page.Link
	for _, item := range []page.Link{
		{Kind: "android", Name: "Android", Label: "Unduh di Google Play", URL: settings.AndroidStoreURL},
		{Kind: "ios", Name: "iPhone", Label: "Unduh di App Store", URL: settings.IOSStoreURL},
		{Kind: "windows", Name: "Windows", Label: "Unduh untuk Windows", URL: settings.WindowsDownloadURL},
		{Kind: "mac", Name: "Mac", Label: "Unduh untuk Mac", URL: settings.MacDownloadURL},
	} {
		if strings.HasPrefix(item.URL, "https://") {
			links = append(links, item)
		}
	}
	return links
}

func stocks(items []store.Stock) []page.Stock {
	var out []page.Stock
	for _, item := range items {
		if len(out) == 3 {
			break
		}
		if !stockPattern.MatchString(item.Code) {
			continue
		}
		out = append(out, page.Stock{Code: item.Code, Name: item.Name})
	}
	return out
}

func describe(body, username string) string {
	body = strings.TrimSpace(body)
	if body == "" {
		return "Postingan dari @" + username
	}
	if utf8.RuneCountInString(body) <= descriptionMax {
		return body
	}
	return strings.TrimSpace(string([]rune(body)[:descriptionMax-1])) + "…"
}

func scaled(width, height, limit int) (int, int) {
	if width <= 0 || height <= 0 {
		return 0, 0
	}
	if width > limit {
		height = height * limit / width
		width = limit
	}
	return width, height
}

func (s *Server) count(route string, status int) {
	s.statsMu.Lock()
	s.requests[[2]string{route, strconv.Itoa(status)}]++
	s.statsMu.Unlock()
}

func (s *Server) Report() heartbeat.Report {
	failures := s.failures.Load()
	s.settingsMu.Lock()
	ready := s.settings.Ready
	s.settingsMu.Unlock()
	detail := map[string]any{"ready": ready, "store_failures": failures}
	if s.opts.Stats != nil {
		detail["stats_pending"] = s.opts.Stats.Pending()
		detail["stats_dropped"] = s.opts.Stats.Dropped()
	}
	report := heartbeat.Report{Status: heartbeat.StatusOK, Detail: detail}
	if failures >= 3 {
		report.Status = heartbeat.StatusDegraded
		report.Error = "database API unavailable"
	}
	return report
}

func (s *Server) WriteMetrics(w http.ResponseWriter, lastHeartbeat time.Time) {
	s.statsMu.Lock()
	keys := make([][2]string, 0, len(s.requests))
	for k := range s.requests {
		keys = append(keys, k)
	}
	slices.SortFunc(keys, func(a, b [2]string) int {
		if c := strings.Compare(a[0], b[0]); c != 0 {
			return c
		}
		return strings.Compare(a[1], b[1])
	})
	var b strings.Builder
	b.WriteString("# HELP share_link_requests_total Requests by route and HTTP status.\n# TYPE share_link_requests_total counter\n")
	for _, k := range keys {
		fmt.Fprintf(&b, "share_link_requests_total{route=%q,status=%q} %d\n", k[0], k[1], s.requests[k])
	}
	s.statsMu.Unlock()
	fmt.Fprintf(&b, "# HELP share_link_preview_cache_entries Cached post previews.\n# TYPE share_link_preview_cache_entries gauge\nshare_link_preview_cache_entries %d\n", s.previews.size())
	fmt.Fprintf(&b, "# HELP share_link_profile_cache_entries Cached profile previews.\n# TYPE share_link_profile_cache_entries gauge\nshare_link_profile_cache_entries %d\n", s.profiles.size())
	fmt.Fprintf(&b, "# HELP share_link_store_consecutive_failures Consecutive failed database API calls (3 or more = degraded).\n# TYPE share_link_store_consecutive_failures gauge\nshare_link_store_consecutive_failures %d\n", s.failures.Load())
	if t := s.opts.Stats; t != nil {
		fmt.Fprintf(&b, "# HELP share_link_stats_pending_codes Share codes with counts not yet sent to the database.\n# TYPE share_link_stats_pending_codes gauge\nshare_link_stats_pending_codes %d\n", t.Pending())
		fmt.Fprintf(&b, "# HELP share_link_stats_sent_rows_total Stat rows sent to the database.\n# TYPE share_link_stats_sent_rows_total counter\nshare_link_stats_sent_rows_total %d\n", t.Sent())
		fmt.Fprintf(&b, "# HELP share_link_stats_failed_flushes_total Failed attempts to send stats.\n# TYPE share_link_stats_failed_flushes_total counter\nshare_link_stats_failed_flushes_total %d\n", t.Failed())
		fmt.Fprintf(&b, "# HELP share_link_stats_dropped_total Events dropped because too many codes were pending.\n# TYPE share_link_stats_dropped_total counter\nshare_link_stats_dropped_total %d\n", t.Dropped())
	}
	last := int64(0)
	if !lastHeartbeat.IsZero() {
		last = lastHeartbeat.Unix()
	}
	fmt.Fprintf(&b, "# HELP share_link_last_heartbeat_timestamp_seconds Unix time of the last successful heartbeat.\n# TYPE share_link_last_heartbeat_timestamp_seconds gauge\nshare_link_last_heartbeat_timestamp_seconds %d\n", last)
	w.Header().Set("Content-Type", "text/plain; version=0.0.4; charset=utf-8")
	_, _ = w.Write([]byte(b.String()))
}
