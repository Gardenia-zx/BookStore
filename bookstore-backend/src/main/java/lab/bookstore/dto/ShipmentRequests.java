package lab.bookstore.dto;

import java.util.List;
import jakarta.validation.Valid;
import jakarta.validation.constraints.*;
import lab.bookstore.dto.OrderRequests.Line;

public final class ShipmentRequests {
    private ShipmentRequests() {}
    
    public record Prepare(@NotBlank @Pattern(regexp = "[A-Za-z0-9_-]{1,64}") String requestNo,
                   @NotEmpty @Size(max = 100) List<@NotNull @Valid Line> items) {}
    public record Dispatch(@Size(max = 100) String trackingNo) {}
}

