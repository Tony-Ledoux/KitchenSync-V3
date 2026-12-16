package be.kitchensync.file.seed;

import java.awt.Color;
import java.awt.Font;
import java.awt.FontMetrics;
import java.awt.Graphics2D;
import java.awt.RenderingHints;
import java.awt.image.BufferedImage;
import java.io.ByteArrayOutputStream;
import javax.imageio.ImageIO;

/**
 * Puur, headless-vriendelijke generatie van een eenvoudige product-tile:
 * een gekleurd vierkant met de (truncated) productnaam erop. Geen externe
 * afhankelijkheid; deterministisch per {@code (label, color)}.
 *
 * <p>Wordt gebruikt door {@link CatalogPhotoSeed} om 32 test-PNG's te maken
 * voor de globale productcatalogus (API.md §4/§7).
 */
public final class PngGenerator {

    private PngGenerator() {
    }

    private static final int SIZE = 256;

    /** Genereert een PNG-tile (256×256) met [label] gecentreerd op [color]. */
    public static byte[] tile(String label, int color) {
        boolean wasHeadless = Boolean.getBoolean("java.awt.headless");
        System.setProperty("java.awt.headless", "true");
        try {
            BufferedImage img = new BufferedImage(SIZE, SIZE, BufferedImage.TYPE_INT_RGB);
            Graphics2D g = img.createGraphics();
            try {
                g.setRenderingHint(RenderingHints.KEY_ANTIALIASING,
                        RenderingHints.VALUE_ANTIALIAS_ON);
                g.setRenderingHint(RenderingHints.KEY_TEXT_ANTIALIASING,
                        RenderingHints.VALUE_TEXT_ANTIALIAS_ON);

                Color base = new Color(color & 0xFFFFFF);
                g.setColor(base);
                g.fillRect(0, 0, SIZE, SIZE);
                g.setColor(base.darker());
                for (int i = 0; i < 8; i++) {
                    g.drawRect(8 + i, 8 + i, SIZE - 16 - 2 * i, SIZE - 16 - 2 * i);
                }

                drawLabel(g, label);
            } finally {
                g.dispose();
            }
            ByteArrayOutputStream out = new ByteArrayOutputStream();
            ImageIO.write(img, "png", out);
            return out.toByteArray();
        } catch (Exception e) {
            throw new IllegalStateException("PNG-tile kon niet worden gegenereerd: " + label, e);
        } finally {
            if (!wasHeadless) {
                System.clearProperty("java.awt.headless");
            }
        }
    }

    private static void drawLabel(Graphics2D g, String label) {
        String text = label == null ? "" : label.trim();
        Font font = new Font(Font.SANS_SERIF, Font.BOLD, 30);
        g.setFont(font);
        FontMetrics fm = g.getFontMetrics();

        // Truncate (met "…") als de label te breed is voor de tile.
        int maxWidth = SIZE - 48;
        if (fm.stringWidth(text) > maxWidth) {
            while (text.length() > 1 && fm.stringWidth(text + "…") > maxWidth) {
                text = text.substring(0, text.length() - 1);
            }
            text = text + "…";
        }

        int x = (SIZE - fm.stringWidth(text)) / 2;
        int y = (SIZE - fm.getHeight()) / 2 + fm.getAscent();
        g.setColor(Color.WHITE);
        g.drawString(text, x, y);
    }
}
