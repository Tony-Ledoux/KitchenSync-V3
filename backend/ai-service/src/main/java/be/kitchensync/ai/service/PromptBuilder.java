package be.kitchensync.ai.service;

import be.kitchensync.ai.context.HouseholdContext;
import be.kitchensync.ai.context.ProductInfo;
import be.kitchensync.ai.web.dto.GenerateRecipeRequest;

import java.util.Locale;

/**
 * De Nederlandse system- en user-prompts voor {@code POST /ai/generate-recipe}
 * (API.md §8). Statelos: beide prompts zijn een pure functie van de aanvraag
 * en de huishoudens-context. Aparte klasse van de orkestratie en de parser
 * (SRP: prompt-wijzigingen raken alleen dit bestand).
 */
final class PromptBuilder {

    private PromptBuilder() {
    }

    // ── Prompts (Nederlands; JSON-only) ─────────────────────────────────

    static String buildSystemPrompt() {
        return """
                Je bent een koks-assistent voor een Belgisch huishouden. \
                Op basis van de beschikbare producten stel je EEN nieuw recept voor.

                Antwoord met ENKEL een geldig JSON-object — geen markdown, \
                geen toelichting, geen codeblokken — exact met deze structuur:

                {
                  "name": "naam van het recept",
                  "description": "korte omschrijving (max 2 zinnen)",
                  "category": "ontbijt-brunch | lunch-broodjes | voorgerechten-hapjes | soepen-salades | \
                               hoofdgerechten | bijgerechten-sauzen | desserts-gebak | dranken-smoothies",
                  "portions": 4,
                  "prepMinutes": 20,
                  "cookMinutes": 30,
                  "ingredients": [
                    {"productId": "<uuid uit de productlijst, of null>",
                     "name": "productnaam", "quantity": 250, "unit": "gram"}
                  ],
                  "steps": ["stap 1", "stap 2"],
                  "newProducts": [
                    {"name": "productnaam", "unit": "gram",
                     "units": [{"name": "pakje", "baseAmount": 250, "baseUnit": "gram"}],
                     "category": "<categorie-id uit de categorie-lijst>",
                     "allergens": ["melk"],
                     "storage": {"preferred": "KAST",
                                 "closed": {"KAST": "P30D"},
                                 "open": {"KAST": "P7D"}}}
                  ]
                }

                Regels (strikt):
                1. Ingrediënten die in de productlijst staan: gebruik ALTIJD hun \
                "productId" en "name".
                2. Ontbreekt een product dat je nodig hebt, dan voeg je het toe in \
                "newProducts" (exact dezelfde naam als in "ingredients", "productId": null) \
                mét alle gevraagde velden: basis-eenheid, een passende categorie-id uit de \
                categorie-lijst, allergenen (alleen slugs uit de allergen-lijst, leeg [] mag), \
                en een realistische "storage": "preferred" uit KAST|IJSKAST|DIEPVRIEZER|ANDER, \
                "closed" = duurtijd gesloten per locatie (ISO-8601, bv. P30D; "EXP" mag ook), \
                en optioneel "open" = duurtijd na openen (ISO-8601).
                3. quantity is altijd een positief getal in de megegeven eenheid.
                4. steps: 3 tot 12 concrete, opeenvolgende bereidingsstappen.
                5. Vermijd de producten en allergenen van de "Vermijd"-lijst strikt — \
                geen enkel ingrediënt mag een van die allergenen bevatten.
                6. Kies een recept dat NIET overlapt met de bestaande recepten, maar \
                gebruik wel de beschikbare producten waar dat kan.
                7. category: kies de best passende van de acht; portions: respecteer \
                de gevraagde porties (standaard 2); tijden in hele minuten.
                """;
    }

    static String buildUserPrompt(GenerateRecipeRequest req, HouseholdContext ctx) {
        StringBuilder b = new StringBuilder();

        b.append("Wensen:\n");
        if (req.description() != null && !req.description().isBlank()) {
            b.append("- Omschrijving: ").append(req.description().trim()).append('\n');
        }
        String cat = req.category() == null ? "" : req.category().trim();
        if (!cat.isEmpty()) {
            b.append("- Gewenste categorie: ").append(cat.toLowerCase(Locale.ROOT)).append('\n');
        }
        if (req.portions() != null) {
            b.append("- Porties: ").append(req.portions()).append('\n');
        }
        if (req.description() == null && cat.isEmpty() && req.portions() == null) {
            b.append("- (geen specifieke wensen — verras me met iets seizijns)\n");
        }

        b.append('\n').append("Beschikbare producten (naam, eenheid; allergenen):\n");
        for (ProductInfo p : ctx.products()) {
            b.append("- ").append(p.name());
            if (p.unit() != null && !p.unit().isBlank()) {
                b.append(" [").append(p.unit()).append("]");
            }
            if (p.allergens() != null && !p.allergens().isEmpty()) {
                b.append(" (allergenen: ").append(String.join(", ", p.allergens())).append(")");
            }
            b.append(" — id: ").append(p.id()).append('\n');
        }

        if (!ctx.recipeNames().isEmpty()) {
            b.append('\n').append("Bestaande recepten van het huishouden (vermijd overlap):\n");
            for (String n : ctx.recipeNames()) {
                b.append("- ").append(n).append('\n');
            }
        }

        b.append('\n').append("Vermijd strikt (allergenen en voorkeuren van leden en kinderen):\n");
        if (ctx.avoidAllergens().isEmpty()) {
            b.append("- allergenen: (geen bekend)\n");
        } else {
            b.append("- allergenen: ");
            for (String a : ctx.avoidAllergens()) {
                String label = ctx.allergens().getOrDefault(a, a);
                b.append(a).append(" (").append(label).append(") ");
            }
            b.append('\n');
        }
        if (ctx.avoidProductNames().isEmpty()) {
            b.append("- producten: (geen bekend)\n");
        } else {
            b.append("- producten: ").append(String.join(", ", ctx.avoidProductNames())).append('\n');
        }

        b.append('\n').append("Productcategorieën (gebruik de id in newProducts[].category):\n");
        ctx.categories().forEach((id, name) ->
                b.append("- ").append(id).append(": ").append(name).append('\n'));

        b.append('\n').append("Geldige allergen-slugs voor newProducts[].allergens: ")
                .append(String.join(", ", ctx.allergens().keySet())).append('\n');
        return b.toString();
    }
}
