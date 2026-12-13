package lab.bookstore.dto;

import jakarta.validation.constraints.*;

public final class AccountRequests {
    private AccountRequests() {}
    
    public record Registration(@NotBlank @Size(max = 64) String loginId,
                        @NotBlank @Size(min = 12, max = 128) String password,
                        @NotBlank @Size(max = 120) String name,
                        @NotBlank @Size(max = 512) String address,
                        @Email @Size(max = 254) String email) {}
    public record Profile(@NotBlank @Size(max = 120) String name,
                   @NotBlank @Size(max = 512) String address,
                   @Email @Size(max = 254) String email) {}
    public record PasswordChange(@NotBlank @Size(max = 128) String oldPassword,
                          @NotBlank @Size(min = 12, max = 128) String newPassword) {}
}

