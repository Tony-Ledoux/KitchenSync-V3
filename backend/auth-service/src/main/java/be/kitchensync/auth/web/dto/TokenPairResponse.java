package be.kitchensync.auth.web.dto;

/** Nieuw token-pair (response van refresh/switch). */
public record TokenPairResponse(String accessToken, String refreshToken) {
}
