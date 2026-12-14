package be.kitchensync.stock.web.dto;

/**
 * Body van {@code POST /stock/inventory/{id}/consume} (API.md §6).
 *
 * <p>Zonder {@code quantityText} = <b>volledig</b> verbruiken (item verdwijnt,
 * 204). Met {@code quantityText} = <b>deels</b> verbruiken: het veld is
 * de <b>overgebleven</b> hoeveelheid die het item krijgt (vrije tekst — de
 * server rekent niet, de app formuleert de rest: "1 fles").
 */
public record ConsumeRequest(
        String quantityText
) {
}
