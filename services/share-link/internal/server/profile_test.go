package server

import (
	"context"
	"net/http"
	"strings"
	"testing"
	"time"

	"olt-social/share-link/internal/stats"
	"olt-social/share-link/internal/store"
)

func publicProfile() store.ProfilePreview {
	return store.ProfilePreview{
		Status: "ok", Handle: "budi_t", Preview: true,
		Author:        store.Author{Username: "Budi_T", DisplayName: "Budi <Trader>", Verified: true, AvatarPath: "u/budi.jpg"},
		Bio:           `Swing $BBCA <b>santai</b>`,
		FollowerCount: 1234, FollowingCount: 56, PostCount: 7,
		CreatedAt: time.Date(2026, 10, 31, 20, 0, 0, 0, time.UTC),
	}
}

func officialProfile() store.ProfilePreview {
	return store.ProfilePreview{
		Status: "ok", Handle: "olt_research", Preview: true,
		Author:        store.Author{Username: "olt_research", DisplayName: "OLT Research", Official: true},
		FollowerCount: 2500000, FollowingCount: 0, PostCount: 310,
	}
}

func profileSource() *fakeSource {
	return &fakeSource{settings: readySettings(), profiles: map[string]store.ProfilePreview{
		"budi_t": publicProfile(), "olt_research": officialProfile(),
	}}
}

func TestProfilePageShowsTheCardAndEscapesContent(t *testing.T) {
	rec := get(t, newServer(profileSource()), http.MethodGet, "/u/Budi_T")
	if rec.Code != http.StatusOK {
		t.Fatalf("status = %d", rec.Code)
	}
	body := rec.Body.String()
	for _, want := range []string{
		`<meta property="og:type" content="profile">`,
		`<meta property="og:title" content="Budi &lt;Trader&gt; (@budi_t) di OLT">`,
		`<meta property="og:url" content="https://share.olt.test/u/budi_t">`,
		`<meta property="og:image" content="https://share.olt.test/u/budi_t/avatar">`,
		`<meta name="twitter:card" content="summary">`,
		`<h1 class="name">Budi &lt;Trader&gt;`,
		`<span class="sr">Terverifikasi</span>`,
		`<div class="meta">@budi_t</div>`,
		`Swing <span class="tag">$BBCA</span> &lt;b&gt;santai&lt;/b&gt;`,
		`<b>1.234</b> pengikut`,
		`<b>56</b> mengikuti`,
		`<b>7</b> postingan`,
		`Bergabung Nov 2026`,
		`src="/u/budi_t/avatar"`,
		`href="olt://u/budi_t"`,
		`href="/u/budi_t/get/android"`,
		`bukan rekomendasi investasi`,
	} {
		if !strings.Contains(body, want) {
			t.Errorf("page is missing %q", want)
		}
	}
}

func TestOfficialProfileHidesFollowingAndSaysItIsOfficial(t *testing.T) {
	body := get(t, newServer(profileSource()), http.MethodGet, "/u/olt_research").Body.String()
	for _, want := range []string{`@olt_research · Akun resmi`, `<b>2.500.000</b> pengikut`, `<div class="avatar initials" aria-hidden="true">OR</div>`} {
		if !strings.Contains(body, want) {
			t.Errorf("page is missing %q", want)
		}
	}
	if strings.Contains(body, "mengikuti") || strings.Contains(body, "og:image") {
		t.Fatal("official profile must not show a following count or an avatar it does not have")
	}
}

func TestUnknownOrInvalidProfilesAre404WithoutContent(t *testing.T) {
	s := newServer(profileSource())
	for _, path := range []string{"/u/tidak_ada", "/u/ab", "/u/" + strings.Repeat("a", 31), "/u/bad-handle"} {
		rec := get(t, s, http.MethodGet, path)
		if rec.Code != http.StatusNotFound || !strings.Contains(rec.Body.String(), "Profil tidak tersedia") {
			t.Errorf("%s status = %d", path, rec.Code)
		}
	}
	disabled := profileSource()
	disabled.settings.Ready = false
	if rec := get(t, newServer(disabled), http.MethodGet, "/u/budi_t"); rec.Code != http.StatusNotFound || strings.Contains(rec.Body.String(), "Budi") {
		t.Fatalf("disabled links status = %d", rec.Code)
	}
}

func TestProfilePreviewOffShowsNoProfileContent(t *testing.T) {
	src := profileSource()
	src.profiles["budi_t"] = store.ProfilePreview{Status: "ok", Handle: "budi_t"}
	body := get(t, newServer(src), http.MethodGet, "/u/budi_t").Body.String()
	if !strings.Contains(body, "Buka di aplikasi untuk melihat profil ini.") || strings.Contains(body, "pengikut") {
		t.Fatalf("preview off page = %s", body)
	}
}

func TestProfileAvatarIsTheOnlyProfileImage(t *testing.T) {
	src := profileSource()
	s := newServer(src)
	if rec := get(t, s, http.MethodGet, "/u/budi_t/avatar"); rec.Code != http.StatusOK || src.avatarPath != "u/budi.jpg" {
		t.Fatalf("avatar status = %d path = %q", rec.Code, src.avatarPath)
	}
	for _, path := range []string{"/u/olt_research/avatar", "/u/budi_t/image", "/u/tidak_ada/avatar"} {
		if rec := get(t, s, http.MethodGet, path); rec.Code != http.StatusNotFound {
			t.Errorf("%s status = %d", path, rec.Code)
		}
	}
	if got := src.count("profile"); got != 3 {
		t.Fatalf("profile previews must be cached per handle, calls = %d", got)
	}
}

func TestProfileStatsAreCountedByHandle(t *testing.T) {
	src := profileSource()
	src.previews = map[string]store.Preview{code: publicPost()}
	s := newServer(src)
	s.opts.Stats = stats.New(100)

	send(t, s, http.MethodGet, "/u/budi_t", browser)
	send(t, s, http.MethodGet, "/u/BUDI_T", browser)
	send(t, s, http.MethodGet, "/u/budi_t", "WhatsApp/2.23.20.0")
	send(t, s, http.MethodPost, "/u/budi_t/open", browser)
	if rec := send(t, s, http.MethodGet, "/u/budi_t/open", browser); rec.Code != http.StatusMethodNotAllowed {
		t.Fatalf("GET open status = %d", rec.Code)
	}
	if rec := send(t, s, http.MethodGet, "/u/budi_t/get/mac", browser); rec.Code != http.StatusFound {
		t.Fatalf("download status = %d", rec.Code)
	}
	send(t, s, http.MethodGet, "/p/"+code, browser)
	send(t, s, http.MethodPost, "/u/tidak_ada/open", browser)
	send(t, s, http.MethodGet, "/u/tidak_ada", browser)

	sink := &statsSink{}
	if err := s.opts.Stats.Flush(context.Background(), sink); err != nil {
		t.Fatal(err)
	}
	rows := map[string]stats.Row{}
	for _, row := range sink.rows {
		rows[row.Code+"@"+row.Handle] = row
	}
	if got, want := rows["@budi_t"], (stats.Row{Handle: "budi_t", Views: 2, Previews: 1, Opens: 1, Mac: 1}); got != want {
		t.Fatalf("profile row = %+v, want %+v", got, want)
	}
	if got := rows[code+"@"]; got.Views != 1 || len(rows) != 2 {
		t.Fatalf("rows = %+v", sink.rows)
	}
}
