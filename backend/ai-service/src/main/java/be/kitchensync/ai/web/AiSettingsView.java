package be.kitchensync.ai.web;

/**
 * Retour van {@code GET/PUT /ai/settings} (API.md §8, v0.1.21):
 * wat alle leden mogen zien. {@code keyPreview} = laatste 4 tekens van de
 * key (herkenning, géén waarde); de volle key wordt **nooit**
 * teruggegeven — ook niet aan de OWNER.
 *
 * <p>{@code configured = false} + lege velden = het huishouden heeft nog
 * geen instelling (OWNER: nog invullen; MEMBER: "de eigenaar beheert
 * de AI-instellingen").
 */
public record AiSettingsView(
        boolean configured,
        String baseUrl,
        String model,
        String keyPreview) {
}
