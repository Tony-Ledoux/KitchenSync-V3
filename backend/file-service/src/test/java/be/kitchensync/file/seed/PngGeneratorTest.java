package be.kitchensync.file.seed;

import org.junit.jupiter.api.Test;

import javax.imageio.ImageIO;
import java.awt.image.BufferedImage;
import java.io.ByteArrayInputStream;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * Unit-test op de PNG-tegelgeneratie: het resultaat is een geldige,
 * 256×256 PNG die {@link ImageIO} terug kan lezen (dus écht een PNG,
 * geen corrupte/lege buffer).
 */
class PngGeneratorTest {

    @Test
    void tileIsAReadablePng() throws Exception {
        byte[] png = PngGenerator.tile("Melk", 0x44AA88);

        assertThat(png).isNotEmpty();
        BufferedImage img = ImageIO.read(new ByteArrayInputStream(png));
        assertThat(img).isNotNull();
        assertThat(img.getWidth()).isEqualTo(256);
        assertThat(img.getHeight()).isEqualTo(256);
    }

    @Test
    void emptyLabelStillYieldsAPng() throws Exception {
        byte[] png = PngGenerator.tile("", 0x112233);
        assertThat(ImageIO.read(new ByteArrayInputStream(png))).isNotNull();
    }
}
