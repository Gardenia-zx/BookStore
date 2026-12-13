package lab.bookstore.dto;

import java.math.BigDecimal;
import jakarta.validation.constraints.*;

public final class InquiryRequests {
    private InquiryRequests() {}
    
    public record Create(@Size(max = 32) String bookNo, @Size(max = 255) String title,
                  @NotNull @Min(1) @Max(1_000_000) Integer quantity) {}
    public record Reply(@NotBlank @Size(max = 1000) String text,
                 @DecimalMin("0.00") @Digits(integer = 12, fraction = 2) BigDecimal unitPrice) {}
}

