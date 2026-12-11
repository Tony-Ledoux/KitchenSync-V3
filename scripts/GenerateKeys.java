import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.FileSystems;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.nio.file.attribute.PosixFilePermissions;
import java.security.KeyPair;
import java.security.KeyPairGenerator;
import java.security.SecureRandom;
import java.util.Base64;
import java.util.Set;

/**
 * OS-agnostic RS256 dev-keypair generator (pure JDK — no dependencies).
 *
 * Usage (from the repository root, any OS):
 *   java scripts/GenerateKeys.java                -> writes infra/keys/private.pem + public.pem
 *   java scripts/GenerateKeys.java <outDir>       -> writes <outDir>/private.pem + public.pem
 *
 * Idempotent: existing keys are left untouched.
 * Formats: PKCS#8 ("BEGIN PRIVATE KEY") and X.509 ("BEGIN PUBLIC KEY") —
 * both parseable by io.jsonwebtoken.security.PemReader (auth-service signs,
 * api-gateway verifies).
 */
public class GenerateKeys {

    private static final int RSA_BITS = 2048;

    public static void main(String[] args) throws Exception {
        Path outDir = args.length > 0
                ? Paths.get(args[0]).toAbsolutePath().normalize()
                : Paths.get("infra/keys").toAbsolutePath().normalize();

        Path privatePem = outDir.resolve("private.pem");
        Path publicPem = outDir.resolve("public.pem");

        if (Files.exists(privatePem) && Files.exists(publicPem)) {
            System.out.println("Keys already exist in " + outDir + " — leaving them untouched.");
            System.out.println("Delete them first if you want to regenerate.");
            return;
        }
        if (Files.exists(privatePem) ^ Files.exists(publicPem)) {
            System.out.println("WARNING: only one of private.pem/public.pem exists in " + outDir
                    + ". Overwriting both with a fresh pair.");
        }

        Files.createDirectories(outDir);

        KeyPairGenerator generator = KeyPairGenerator.getInstance("RSA");
        generator.initialize(RSA_BITS, new SecureRandom());
        KeyPair keyPair = generator.generateKeyPair();

        writePem(privatePem, "PRIVATE KEY", keyPair.getPrivate().getEncoded());
        writePem(publicPem, "PUBLIC KEY", keyPair.getPublic().getEncoded());

        try {
            // best effort; Windows throws UnsupportedOperationException
            Files.setPosixFilePermissions(privatePem,
                    PosixFilePermissions.fromString("rw-------"));
            Files.setPosixFilePermissions(publicPem,
                    PosixFilePermissions.fromString("rw-r--r--"));
        } catch (UnsupportedOperationException ignored) {
            // non-POSIX filesystem — default permissions apply
        }

        System.out.println("Generated " + RSA_BITS + "-bit RS256 dev keypair:");
        System.out.println("  " + privatePem + "   (auth-service only)");
        System.out.println("  " + publicPem + "    (api-gateway only)");
        System.out.println();
        System.out.println("NOTE: dev keys only. Rotate before any non-local deployment.");
    }

    private static void writePem(Path file, String label, byte[] der)
            throws IOException {
        String base64 = Base64.getMimeEncoder(64, "\n".getBytes(StandardCharsets.US_ASCII))
                .encodeToString(der);
        String pem = "-----BEGIN " + label + "-----\n" + base64
                + "\n-----END " + label + "-----\n";
        Files.writeString(file, pem, StandardCharsets.US_ASCII);
    }
}
