package be.kitchensync.recipe.web.dto;

import java.util.List;

/**
 * Galerij-bijwerken ({@code PUT /recipes/{id}/photos}, API.md §4).
 *
 * <p>{@code PUT} = <b>volledige vervanging</b> van de galerij:
 * <ul>
 *   <li>{@code photoRefs} — de nieuwe, volledige lijst van file-refs
 *       (afgevaardigd via file-service, scope {@code recipes});
 *       leeg = alle foto's wissen. Verplicht (geen tri-state bij PUT).</li>
 *   <li>{@code mainPhotoRef} — de nieuwe hoofd-foto; moet één van de
 *       {@code photoRefs} zijn ({@code 400} anders); {@code null}/{@code ""}
 *       = géén hoofd-foto.</li>
 * </ul>
 *
 * <p>Alleen <b>huishoud-eigen</b> recepten; globaal of andermans → {@code 404}
 * (anti-lek). Verwijderde foto's blijven in de file-storage staan tot GC
 * (het contract voorziet géén foto-removal via recipe-service).
 */
public record UpdateRecipePhotosRequest(
        List<String> photoRefs,
        String mainPhotoRef
) {
}
