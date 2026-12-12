package be.kitchensync.auth.util;

import com.google.zxing.BarcodeFormat;
import com.google.zxing.EncodeHintType;
import com.google.zxing.common.BitMatrix;
import com.google.zxing.qrcode.QRCodeWriter;
import com.google.zxing.qrcode.decoder.ErrorCorrectionLevel;

import javax.imageio.ImageIO;
import java.awt.Color;
import java.awt.image.BufferedImage;
import java.io.ByteArrayOutputStream;
import java.util.Base64;
import java.util.Map;

/**
 * QR-code als PNG voor in de e-mail (API.md §3, v0.1.6).
 *
 * <p>Alleen ZXing <i>core</i> ({@link QRCodeWriter}) + JDK ImageIO voor de
 * PNG — géén apart {@code javase}-artifact nodig. Headless-vriendelijk
 * (geen display vereist).
 */
public final class QrPng {

    private QrPng() {
    }

    /**
     * Genereert een 320×320 QR-code van {@code content} (de reset-link) en
     * geeft de PNG-bytes. Error-correction {@code M}: een deel van de code
     * mag deels bedekt/verschaald zijn en blijft leesbaar.
     *
     * @throws IllegalStateException bij een onverwachte generatiefout
     */
    public static byte[] toPng(String content) {
        try {
            Map<EncodeHintType, ?> hints = Map.of(
                    EncodeHintType.ERROR_CORRECTION, ErrorCorrectionLevel.M);
            BitMatrix matrix = new QRCodeWriter().encode(content, BarcodeFormat.QR_CODE,
                    320, 320, hints);
            BufferedImage image = new BufferedImage(matrix.getWidth(), matrix.getHeight(),
                    BufferedImage.TYPE_INT_RGB);
            for (int x = 0; x < matrix.getWidth(); x++) {
                for (int y = 0; y < matrix.getHeight(); y++) {
                    image.setRGB(x, y, matrix.get(x, y) ? Color.BLACK.getRGB() : Color.WHITE.getRGB());
                }
            }
            ByteArrayOutputStream out = new ByteArrayOutputStream();
            ImageIO.write(image, "png", out);
            return out.toByteArray();
        } catch (Exception e) {
            throw new IllegalStateException("QR-code genereren mislukt", e);
        }
    }

    /** PNG-bytes als base64 — voor {@code <img src="data:image/png;base64,…">} in de e-mail. */
    public static String toPngBase64(String content) {
        return Base64.getEncoder().encodeToString(toPng(content));
    }
}
