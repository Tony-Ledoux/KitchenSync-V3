package be.kitchensync.recipe;

import be.kitchensync.recipe.domain.Allergen;
import be.kitchensync.recipe.repository.AllergenRepository;
import be.kitchensync.recipe.service.AllergenService;
import be.kitchensync.recipe.web.dto.AllergenDto;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.InjectMocks;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.springframework.data.domain.Sort;

import java.util.List;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.when;

@ExtendWith(MockitoExtension.class)
class AllergenServiceTest {

    @Mock
    AllergenRepository repository;

    @InjectMocks
    AllergenService service;

    @Test
    void listReturnsAllergensInOrderAsDto() {
        when(repository.findAll(any(Sort.class))).thenReturn(List.of(
                new Allergen("gluten", "Gluten (vrije gluten)", List.of("Tarwe", "Brood"), 1),
                new Allergen("sesam", "Sesam", List.of("Tahini"), 11)));

        List<AllergenDto> result = service.list();

        assertThat(result).extracting(AllergenDto::id).containsExactly("gluten", "sesam");
        assertThat(result.get(0).name()).isEqualTo("Gluten (vrije gluten)");
        assertThat(result.get(0).examples()).containsExactly("Tarwe", "Brood");
    }

    @Test
    void listReturnsEmptyListWhenNoAllergens() {
        when(repository.findAll(any(Sort.class))).thenReturn(List.of());
        assertThat(service.list()).isEmpty();
    }
}
