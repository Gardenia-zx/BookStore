package lab.bookstore.dto;

import java.util.List;
import jakarta.validation.Valid;
import jakarta.validation.constraints.*;

public final class StockRequests {
    private StockRequests() {}
    public record Line(@NotBlank @Size(max=32) String bookNo, @Min(1) @Max(1000000) int quantity) {}
    public record Receipt(@NotBlank @Pattern(regexp="[A-Za-z0-9_-]{1,64}") String requestNo,
                          @NotEmpty @Size(max=100) List<@NotNull @Valid Line> items) {}
    public record Register(@NotBlank @Pattern(regexp="[A-Za-z0-9_-]{1,64}") String requestNo,
                           @NotBlank @Size(max=32) String bookNo, @Min(1) @Max(1000000) int quantity,
                           @Positive Long supplierId) {}
    public record EditShortage(@NotNull @Min(0) @Max(1000000) Integer remainingQty, @Positive Long supplierId) {}
    public record PurchaseLine(@Positive long shortageId, @Min(1) @Max(1000000) int quantity) {}
    public record Purchase(@NotBlank @Pattern(regexp="[A-Za-z0-9_-]{1,64}") String requestNo,
                           @Positive long supplierId, @NotEmpty @Size(max=100) List<@NotNull @Valid PurchaseLine> items) {}
    public record Policy(@NotNull @Min(0) @Max(1000000) Integer minStockQty) {}
}
