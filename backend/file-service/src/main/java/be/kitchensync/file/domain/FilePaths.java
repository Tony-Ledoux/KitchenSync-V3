package be.kitchensync.file.domain;

import java.util.List;

/**
 * Pure pad-logica voor de objecten in de bucket (API.md §7) — los van S3,
 * dus unit-testbaar zonder infrastructuur.
 *
 * <p>Paden (zonder de "files/"-prefix die de client ziet):
 * <ul>
 *   <li>{@code public/catalog/{uuid}.{ext}} — globale catalogus (vrij leesbaar);</li>
 *   <li>{@code {householdId}/{scope}/{uuid}.{ext}} — tenant-gescopet
 *       ({@code recipes}, {@code products}, {@code avatars});</li>
 *   <li>{@code {householdId}/recipes/{recipeId}/{uuid}.{ext}} — recept-galerij
 *       (optionele {@code recipeId}).</li>
 * </ul>
 *
 * <p>Tenant-check (API.md §2.3, §7): de eerste padsegment van een
 * non-public pad is het huishouden; mismatch met {@code X-Household-Id}
 * (of afwezigheid van die header) = {@code 404} — niet 403 (anti-lek).
 */
public final class FilePaths {

    private FilePaths() {
    }

    /** De prefix die de client in {@code avatarRef}/URL's ziet. */
    public static final String URL_PREFIX = "files/";

    /**
     * Bouwt het object-pad voor een upload.
     *
     * @param scope      geldige scope (niet {@code null})
     * @param householdId tenant voor de non-public scopes; {@code null} mag
     *                    alleen voor {@link FileScope#catalog}
     * @param recipeId   optioneel recept (alleen zinvol voor {@code recipes})
     * @param objectId   uuid van het object (genereerd door de aanroeper)
     * @param extension  {@code jpg} of {@code png}
     */
    public static String uploadKey(FileScope scope, String householdId,
                                   String recipeId, String objectId, String extension) {
        if (scope.isPublic()) {
            return "public/catalog/" + objectId + "." + extension;
        }
        String base = householdId + "/" + scope.name().toLowerCase();
        if (recipeId != null && !recipeId.isBlank()) {
            base = base + "/" + recipeId;
        }
        return base + "/" + objectId + "." + extension;
    }

    /**
     * Splitst een pad in segments; levert {@code null} als het pad ongeldig
     * is (leeg, of bevat een ongeldige segment).
     */
    public static List<String> parsePath(String rawPath) {
        if (rawPath == null || rawPath.isBlank()) {
            return null;
        }
        String normalized = rawPath.trim();
        if (normalized.startsWith("/") || normalized.endsWith("/")
                || normalized.contains("//")) {
            return null;
        }
        List<String> segments = List.of(normalized.split("/"));
        for (String segment : segments) {
            if (segment.isEmpty()
                    || segment.contains("..")
                    || segment.contains("..%2F")) {
                return null;
            }
        }
        return segments;
    }

    /** Eerste padsegment = tenant (of {@code "public"}); {@code null} bij <2 segments. */
    public static String tenantOf(List<String> segments) {
        if (segments == null || segments.size() < 2) {
            return null;
        }
        return segments.get(0);
    }

    /** {@code true} als het pad onder {@code public/…} woont. */
    public static boolean isPublic(List<String> segments) {
        return segments != null
                && segments.get(0).equalsIgnoreCase("public");
    }

    /**
     * Tenant-check voor een non-public pad: de eerste segment moet exact
     * met de header-waarde overeenkomen. {@code null} header = check faalt
     * (setup-sessie of direct service-call buiten de gateway).
     */
    public static boolean tenantMatches(List<String> segments, String requestedHouseholdId) {
        if (isPublic(segments) || requestedHouseholdId == null || requestedHouseholdId.isBlank()) {
            return false;
        }
        return segments.get(0).equals(requestedHouseholdId);
    }
}
