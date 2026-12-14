package be.kitchensync.ai.llm;

import com.fasterxml.jackson.annotation.JsonIgnoreProperties;
import com.fasterxml.jackson.annotation.JsonProperty;

/**
 * Eén model uit de provider-lijst (API.md §8: {@code [{id, owned_by?}]}).
 * [ownedBy] ontbreekt bij een aantal providers (bv. Ollama) → {@code null}.
 */
@JsonIgnoreProperties(ignoreUnknown = true)
public record ModelDto(
        String id,
        @JsonProperty("owned_by") String ownedBy) {
}
