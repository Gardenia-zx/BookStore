package lab.bookstore.dto;

import java.math.BigDecimal;
import jakarta.validation.constraints.*;

public final class SupplierRequests {
    private SupplierRequests() {}
    
    public record Create(@NotBlank @Size(max = 200) String name, @Size(max = 255) String contactInfo,
                  @NotBlank @Size(max = 64) String loginId,
                  @NotBlank @Size(min = 12, max = 128) String password) {}
    public record Profile(@NotBlank @Size(max = 200) String name, @Size(max = 255) String contactInfo) {}
    public record Listing(@NotBlank @Size(max = 255) String title, @Size(max = 200) String publisherName,
                   @DecimalMin("0.00") @Digits(integer = 12, fraction = 2) BigDecimal offerPrice,
                   @PositiveOrZero Integer availableQty, @NotNull Boolean published) {}
    public record Match(@NotBlank @Size(max = 32) String bookNo) {}
}

