package exchange

import (
	"context"
	"crypto/sha256"
	"errors"
	"fmt"
	"time"

	"olt-social/auth-bridge/internal/identity"
	"olt-social/auth-bridge/internal/olt"
)

var ErrBanned = errors.New("user is banned from social features")

type RejoinCooldownError struct {
	Until time.Time
}

func (e *RejoinCooldownError) Error() string {
	return "deleted account cannot rejoin until " + e.Until.UTC().Format(time.RFC3339)
}

type Profile struct {
	ID          string     `json:"id"`
	OLTUserID   string     `json:"olt_user_id"`
	Username    string     `json:"username"`
	DisplayName *string    `json:"display_name"`
	AvatarURL   *string    `json:"avatar_url"`
	IsVerified  bool       `json:"is_verified"`
	Banned      bool       `json:"banned,omitempty"`
	BanEndsAt   *time.Time `json:"ban_ends_at,omitempty"`
	RejoinAt    *time.Time `json:"rejoin_at,omitempty"`
}

type ProfileInput struct {
	ID          string
	OLTUserID   string
	Username    string
	DisplayName string
	Email       string
}

type ProfileStore interface {
	UpsertProfile(ctx context.Context, in ProfileInput) (Profile, error)
}

type AccountLinker interface {
	ReplaceAccountLinks(ctx context.Context, profileID string, accounts []string) (int, error)
}

type AccountLinks struct {
	Present   bool
	Malformed bool
	Linked    int
	Ignored   int
	Err       error
}

type Identity struct {
	Profile  Profile      `json:"profile"`
	Accounts AccountLinks `json:"-"`
}

type Cache interface {
	Get(ctx context.Context, key [32]byte) (Identity, bool)
	Set(ctx context.Context, key [32]byte, id Identity, ttl time.Duration)
}

type Service struct {
	verifier olt.Verifier
	store    ProfileStore
	cache    Cache
	ttl      time.Duration
	flights  group[[32]byte, Identity]
}

func NewService(verifier olt.Verifier, store ProfileStore, cache Cache, ttl time.Duration) *Service {
	return &Service{verifier: verifier, store: store, cache: cache, ttl: ttl}
}

func (s *Service) Resolve(ctx context.Context, oltToken string) (Identity, bool, error) {
	key := sha256.Sum256([]byte(oltToken))
	if s.enabled() {
		if hit, ok := s.cache.Get(ctx, key); ok {
			return hit, true, nil
		}
	}
	id, shared, err := s.flights.do(ctx, key, func(ctx context.Context) (Identity, error) {
		return s.resolve(ctx, key, oltToken)
	})
	if !shared {
		return id, false, err
	}
	id = Identity{Profile: id.Profile}
	return id, err == nil, err
}

func (s *Service) resolve(ctx context.Context, key [32]byte, oltToken string) (Identity, error) {
	user, err := s.verifier.Verify(ctx, oltToken)
	if err != nil {
		return Identity{}, err
	}

	profile, err := s.store.UpsertProfile(ctx, ProfileInput{
		ID:          identity.UserID(user.ID),
		OLTUserID:   user.ID,
		Username:    user.Username,
		DisplayName: user.DisplayName,
		Email:       user.Email,
	})
	if err != nil {
		return Identity{}, fmt.Errorf("upsert profile: %w", err)
	}
	if profile.RejoinAt != nil {
		if profile.Banned {
			return Identity{Profile: profile}, ErrBanned
		}
		return Identity{Profile: profile}, &RejoinCooldownError{Until: *profile.RejoinAt}
	}
	id := Identity{Profile: profile, Accounts: s.linkAccounts(ctx, profile.ID, user.Accounts)}
	if profile.Banned {
		return id, ErrBanned
	}

	if s.enabled() && id.Accounts.Err == nil {
		s.cache.Set(ctx, key, Identity{Profile: id.Profile}, s.ttl)
	}
	return id, nil
}

func (s *Service) enabled() bool { return s.cache != nil && s.ttl > 0 }

func (s *Service) linkAccounts(ctx context.Context, profileID string, claim *olt.AccountClaim) AccountLinks {
	if claim == nil {
		return AccountLinks{}
	}
	result := AccountLinks{Present: true, Malformed: claim.Malformed, Ignored: claim.Ignored}
	if claim.Malformed {
		return result
	}
	linker, ok := s.store.(AccountLinker)
	if !ok {
		result.Err = errors.New("account link store unavailable")
		return result
	}
	linked, err := linker.ReplaceAccountLinks(ctx, profileID, claim.IDs)
	if err != nil {
		result.Err = fmt.Errorf("account links: %w", err)
		return result
	}
	result.Linked = linked
	result.Ignored += max(len(claim.IDs)-linked, 0)
	return result
}
