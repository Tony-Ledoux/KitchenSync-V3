package be.kitchensync.auth.web.dto;

import java.util.List;

/** `POST /auth/login` en `POST /auth/switch` (API.md §3). */
public record LoginResponse(
        String accessToken,
        String refreshToken,
        UserResponse user,
        List<HouseholdDto> households
) {
}
