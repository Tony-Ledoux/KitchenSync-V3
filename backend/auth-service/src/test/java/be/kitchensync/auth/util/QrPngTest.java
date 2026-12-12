package be.kitchensync.auth.util;

import com.google.zxing.BinaryBitmap;
import com.google.zxing.RGBLuminanceSource;
import com.google.zxing.common.HybridBinarizer;
import com.google.zxing.qrcode.QRCodeReader;
import org.junit.jupiter.api.Test;

import javax.imageio.ImageIO;
import java.awt.image.BufferedImage;
import java.io.ByteArrayInputStream;
import java.util.Base64;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * QR-code (API.md §3 v0.1.6): de PNG in de reset-e-mail moet écht decodeerbaar
 * zijn naar de reset-link — anders scan de user nergens op.
 */
class QrPngTest {

    private static final String LINK = "http://localhost:3000/reset-password/abc123-xyz";

    @Test
    void pngIsValidAndDecodesToLink() throws Exception {
        byte[] png = QrPng.toPng(LINK);

        // PNG-magic bytes (89 50 4E 47 0D 0A 1A 0A).
        assertThat(png[0]).isEqualTo((byte) 0x89);
        assertThat(png[1]).isEqualTo((byte) 'P');
        assertThat(png[2]).isEqualTo((byte) 'N');
        assertThat(png[3]).isEqualTo((byte) 'G');

        BufferedImage image = ImageIO.read(new ByteArrayInputStream(png));
        assertThat(image).as("ImageIO herkent het als echte PNG").isNotNull();
        assertThat(image.getWidth()).isEqualTo(320);
        assertThat(image.getHeight()).isEqualTo(320);

        // Terug-lezen: de QR-code bevat exact de reset-link.
        int[] rgb = new int[image.getWidth() * image.getHeight()];
        image.getRGB(0, 0, image.getWidth(), image.getHeight(), rgb, 0, image.getWidth());
        String content = new QRCodeReader()
                .decode(new BinaryBitmap(
                        new HybridBinarizer(new RGBLuminanceSource(image.getWidth(), image.getHeight(), rgb))))
                .getText();
        assertThat(content).isEqualTo(LINK);
    }

    @Test
    void base64RoundTripsToSamePng() {
        byte[] png = QrPng.toPng(LINK);
        String base64 = QrPng.toPngBase64(LINK);
        assertThat(Base64.getDecoder().decode(base64)).containsExactly(png);
    }
}
