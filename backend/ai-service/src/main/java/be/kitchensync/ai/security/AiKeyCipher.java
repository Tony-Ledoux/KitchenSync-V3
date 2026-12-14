package be.kitchensync.ai.security;

import javax.crypto.Cipher;
import javax.crypto.spec.GCMParameterSpec;
import javax.crypto.spec.SecretKeySpec;

import java.nio.charset.StandardCharsets;
import java.security.GeneralSecurityException;
import java.security.SecureRandom;
import java.util.Base64;

/**
 * AES-256-GCM-versleuteling van de per-huishouden LLM-API-key
 * (API.md §8 v0.1.21): de ruwe key staat **nooit** in de DB — alleen
 * {@code base64(iv(12) ‖ ciphertext ‖ GCM-tag(16))}. Willekeurige IV per
 * write; de GCM-tag dekt integriteit (een gewijzigde master-key maakt de
 * opgeslagen key onleesbaar in plaats van "ongesleutelde tekst te onthullen").
 *
 * <p>De master-key komt uit {@code .env} ({@code AI_ENCRYPTION_KEY}, 64 hex
 * chars = 32 bytes) — AGENTS.md: echte secrets alleen via .env, dev-default
 * mag in {@code application.yml}.
 *
 * <p>Deze klasse logt **nooit** de plain- of gecodeerde key (API.md §8).
 */
public final class AiKeyCipher {

    private static final int IV_LENGTH = 12;
    private static final int TAG_BITS = 128;

    private final SecretKeySpec key;
    private final SecureRandom random = new SecureRandom();

    public AiKeyCipher(String hexMasterKey) {
        byte[] raw = hexToBytes(hexMasterKey);
        if (raw.length != 32) {
            throw new IllegalStateException(
                    "ai.encryption-key moet 64 hex-tekens (32 bytes) zijn — gevonden: "
                            + raw.length + " bytes. Zet AI_ENCRYPTION_KEY in .env.");
        }
        this.key = new SecretKeySpec(raw, "AES");
    }

    /** Ruwe key → gecodeerde opslagwaarde (base64). */
    public String encrypt(String plainKey) {
        byte[] iv = new byte[IV_LENGTH];
        random.nextBytes(iv);
        byte[] cipherText = doFinal(Cipher.ENCRYPT_MODE, iv, plainKey.getBytes(StandardCharsets.UTF_8));
        byte[] out = new byte[iv.length + cipherText.length];
        System.arraycopy(iv, 0, out, 0, iv.length);
        System.arraycopy(cipherText, 0, out, iv.length, cipherText.length);
        return Base64.getEncoder().encodeToString(out);
    }

    /** Gecodeerde opslagwaarde → ruwe key (alleen op het moment van de LLM-call). */
    public String decrypt(String encoded) {
        byte[] all = Base64.getDecoder().decode(encoded);
        if (all.length <= IV_LENGTH) {
            throw new IllegalStateException("De opgeslagen API-key is onleesbaar (corrupt).");
        }
        byte[] iv = new byte[IV_LENGTH];
        byte[] cipherText = new byte[all.length - IV_LENGTH];
        System.arraycopy(all, 0, iv, 0, IV_LENGTH);
        System.arraycopy(all, IV_LENGTH, cipherText, 0, cipherText.length);
        try {
            byte[] plain = doFinal(Cipher.DECRYPT_MODE, iv, cipherText);
            return new String(plain, StandardCharsets.UTF_8);
        } catch (RuntimeException e) {
            // GCM-authenticatie mislukt (bv. master-key gewijzigd) — de key
            // is onbruikbaar, maar we onthullen geen details naar de client.
            throw new IllegalStateException(
                    "De opgeslagen API-key kan niet worden gelezen (master-key gewijzigd?). "
                            + "Vul de API-key opnieuw in.", e);
        }
    }

    private byte[] doFinal(int mode, byte[] iv, byte[] data) {
        try {
            Cipher cipher = Cipher.getInstance("AES/GCM/NoPadding");
            cipher.init(mode, key, new GCMParameterSpec(TAG_BITS, iv));
            return cipher.doFinal(data);
        } catch (GeneralSecurityException e) {
            throw new IllegalStateException("AES/GCM is niet beschikbaar in deze JDK", e);
        }
    }

    private static byte[] hexToBytes(String hex) {
        if (hex == null) {
            throw new IllegalStateException("ai.encryption-key ontbreekt — zet AI_ENCRYPTION_KEY in .env.");
        }
        String h = hex.trim().toLowerCase(java.util.Locale.ROOT);
        if (h.length() % 2 != 0
                || h.chars().anyMatch(c -> (c < '0' || c > '9') && (c < 'a' || c > 'f'))) {
            throw new IllegalStateException("ai.encryption-key moet hexadecimaal zijn (0-9, a-f).");
        }
        byte[] out = new byte[h.length() / 2];
        for (int i = 0; i < out.length; i++) {
            out[i] = (byte) Integer.parseInt(h.substring(i * 2, i * 2 + 2), 16);
        }
        return out;
    }
}
