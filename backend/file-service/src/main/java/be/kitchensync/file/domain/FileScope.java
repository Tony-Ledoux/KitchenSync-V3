package be.kitchensync.file.domain;

/**
 * Upload-scope uit {@code docs/API.md §7}: bepaalt het object-pad in de
 * bucket.
 *
 * <ul>
 *   <li>{@link #catalog} → {@code public/catalog/…} (globale catalogus,
 *       vrij leesbaar, géén tenant-segment).</li>
 *   <li>{@link #recipes} / {@link #products} / {@link #avatars} →
 *       {@code {householdId}/…} (tenant-gescopet; de eerste padsegment is
 *       het huishouden).</li>
 * </ul>
 */
public enum FileScope {

    recipes,
    products,
    avatars,
    catalog;

    /**
     * Parse de client-opgegeven scope (kleine letters, API-namen in het
     * Engels). {@code null} bij onbekende waarde.
     */
    public static FileScope parse(String raw) {
        if (raw == null) {
            return null;
        }
        try {
            return valueOf(raw.trim().toLowerCase());
        } catch (IllegalArgumentException e) {
            return null;
        }
    }

    /** {@code true} voor scopes onder {@code public/…} (géén tenant-segment). */
    public boolean isPublic() {
        return this == catalog;
    }
}
