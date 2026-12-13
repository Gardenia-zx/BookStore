package lab.bookstore.dto;

import java.math.BigDecimal;
import java.util.List;
import jakarta.validation.Valid;
import jakarta.validation.constraints.*;

public final class CatalogRequests {
    private CatalogRequests() {}
    public record Author(@Positive Long id, @NotBlank @Size(max=100) String name) {}
    public record Book(@NotBlank @Pattern(regexp="[A-Za-z0-9][A-Za-z0-9_.-]{0,31}") String bookNo,
                       @NotBlank @Size(max=255) String title,
                       @NotBlank @Size(max=200) String publisherName,
                       @NotNull @DecimalMin("0.00") @Digits(integer=8,fraction=2) BigDecimal price,
                       @NotBlank @Pattern(regexp="SINGLE|SET") String bookType,
                       @NotEmpty @Size(max=4) List<@NotNull @Valid Author> authors,
                       @NotNull @Size(max=10) List<@NotBlank @Size(max=100) String> keywords,
                       @NotNull @Size(max=100) List<@NotBlank @Size(max=255) String> volumes,
                       @Size(max=60000) String contents, @Size(max=1024) String coverUrl) {}
    public record Availability(@NotNull Boolean active) {}
}
