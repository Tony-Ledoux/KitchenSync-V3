package be.kitchensync.auth.web.dto;

/** Huishouden + rol van de inloggende user; `isCurrent` = de huishoudening voor welke de token is uitgegeven. */
public record HouseholdDto(String householdId, String name, String role, boolean isCurrent) {
}
