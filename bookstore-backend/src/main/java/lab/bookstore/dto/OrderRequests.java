package lab.bookstore.dto;

import java.util.List;
import jakarta.validation.Valid;
import jakarta.validation.constraints.*;

public final class OrderRequests {
    private OrderRequests() {}
    
    public record Line(@NotBlank @Size(max = 32) String bookNo,
                @NotNull @Min(1) @Max(1_000_000) Integer quantity) {}
    public record Place(@NotBlank @Pattern(regexp = "[A-Za-z0-9_-]{1,64}") String requestNo,
                 @NotBlank @Size(max = 512) String shippingAddress,
                 @NotEmpty @Size(max = 100) List<@NotNull @Valid Line> items) {}
}

