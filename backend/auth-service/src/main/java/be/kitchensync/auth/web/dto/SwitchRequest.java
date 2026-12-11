package be.kitchensync.auth.web.dto;

import jakarta.validation.constraints.NotBlank;

public record SwitchRequest(@NotBlank String householdId) {
}
