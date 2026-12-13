package be.kitchensync.file.domain;

import org.junit.jupiter.api.Test;

import static org.assertj.core.api.Assertions.assertThat;

class FileScopeTest {

    @Test
    void parse_kentAlleVierDeScopesHerkenbaar() {
        assertThat(FileScope.parse("recipes")).isEqualTo(FileScope.recipes);
        assertThat(FileScope.parse("products")).isEqualTo(FileScope.products);
        assertThat(FileScope.parse("avatars")).isEqualTo(FileScope.avatars);
        assertThat(FileScope.parse("catalog")).isEqualTo(FileScope.catalog);
    }

    @Test
    void parse_isCaseInsensitiefEnTrimt() {
        assertThat(FileScope.parse(" AVATARS ")).isEqualTo(FileScope.avatars);
    }

    @Test
    void parse_onbekendOfNullIsNull() {
        assertThat(FileScope.parse("onbekend")).isNull();
        assertThat(FileScope.parse(null)).isNull();
        assertThat(FileScope.parse("")).isNull();
    }

    @Test
    void isPublic_alleenCatalog() {
        assertThat(FileScope.catalog.isPublic()).isTrue();
        assertThat(FileScope.recipes.isPublic()).isFalse();
        assertThat(FileScope.products.isPublic()).isFalse();
        assertThat(FileScope.avatars.isPublic()).isFalse();
    }
}
