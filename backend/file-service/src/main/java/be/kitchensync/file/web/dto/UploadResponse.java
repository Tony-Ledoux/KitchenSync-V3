package be.kitchensync.file.web.dto;

/**
 * Upload-antwoord (API.md §7): {@code ref} = het pad zoals de client het
 * in de URL ziet — {@code files/{objectpad}}.
 */
public record UploadResponse(String ref) {
}
