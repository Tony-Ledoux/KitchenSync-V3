package be.kitchensync.mail.web.dto;

import jakarta.validation.Constraint;
import jakarta.validation.ConstraintValidator;
import jakarta.validation.ConstraintValidatorContext;
import jakarta.validation.Payload;

import java.lang.annotation.Documented;
import java.lang.annotation.ElementType;
import java.lang.annotation.Retention;
import java.lang.annotation.RetentionPolicy;
import java.lang.annotation.Target;
import java.util.Base64;

/**
 * Het veld moet geldige (standaard-alphabet) base64 zijn — anders
 * {@code 400 VALIDATION_ERROR} (API.md §9, v0.1.10). Lege waarden
 * vallen onder {@code @NotBlank}, dus die gaat hierheen.
 */
@Documented
@Retention(RetentionPolicy.RUNTIME)
@Target({ElementType.FIELD, ElementType.PARAMETER, ElementType.TYPE_USE})
@Constraint(validatedBy = Base64Encoded.Base64Validator.class)
public @interface Base64Encoded {

    String message() default "Dit veld moet geldige base64 zijn.";

    Class<?>[] groups() default {};

    Class<? extends Payload>[] payload() default {};

    final class Base64Validator implements ConstraintValidator<Base64Encoded, String> {

        @Override
        public boolean isValid(String value, ConstraintValidatorContext context) {
            if (value == null || value.isBlank()) {
                return true;
            }
            try {
                Base64.getDecoder().decode(value);
                return true;
            } catch (IllegalArgumentException e) {
                return false;
            }
        }
    }
}
