package lab.bookstore.dto;

import java.math.BigDecimal;
import jakarta.validation.constraints.*;

public final class BillingRequests {
    private BillingRequests() {}
    
    public record Deposit(@NotBlank @Pattern(regexp = "[A-Za-z0-9_-]{1,64}") String receiptNo,
                   @NotNull @DecimalMin("0.01") @Digits(integer = 12, fraction = 2) BigDecimal amount) {}
    public record Credit(@NotNull @Min(1) @Max(5) Integer gradeNo,
                  @DecimalMin("0.00") @Digits(integer = 12, fraction = 2) BigDecimal creditLimit) {}
}

