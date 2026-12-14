package be.kitchensync.auth.web;

import be.kitchensync.auth.service.AccountDeletionService;
import be.kitchensync.auth.service.AuthService;
import be.kitchensync.auth.web.dto.ChangePasswordRequest;
import be.kitchensync.auth.web.dto.CreateHouseholdRequest;
import be.kitchensync.auth.web.dto.HouseholdDto;
import be.kitchensync.auth.web.dto.LoginRequest;
import be.kitchensync.auth.web.dto.LoginResponse;
import be.kitchensync.auth.web.dto.PatchMeRequest;
import be.kitchensync.auth.web.dto.RefreshRequest;
import be.kitchensync.auth.web.dto.RegisterRequest;
import be.kitchensync.auth.web.dto.SwitchRequest;
import be.kitchensync.auth.web.dto.TokenPairResponse;
import be.kitchensync.auth.web.dto.UserResponse;
import jakarta.validation.Valid;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PatchMapping;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import java.util.List;

/**
 * Endpoints uit `docs/API.md` §3. Tenant-context komt uitsluitend uit
 * de gateway-headers (`X-User-Id`, `X-Household-Id`) — nooit uit de body.
 */
@RestController
@RequestMapping("/auth")
public class AuthController {

    private final AuthService authService;
    private final AccountDeletionService accountDeletion;

    public AuthController(AuthService authService, AccountDeletionService accountDeletion) {
        this.authService = authService;
        this.accountDeletion = accountDeletion;
    }

    // ── Publiek (geen token) ─────────────────────────────────────────

    @PostMapping("/register")
    public UserResponse register(@Valid @RequestBody RegisterRequest req) {
        return authService.register(req);
    }

    @PostMapping("/login")
    public LoginResponse login(@Valid @RequestBody LoginRequest req) {
        return authService.login(req.email(), req.password());
    }

    // ── Intern (alleen de gateway) ────────────────────────────────────

    @PostMapping("/refresh")
    public TokenPairResponse refresh(@Valid @RequestBody RefreshRequest req) {
        return authService.refresh(req.userId(), req.householdId(), req.refreshToken());
    }

    // ── Authenticated (X-User-Id / X-Household-Id) ───────────────────

    /** {@code X-Household-Id} ontbreekt bij een setup-sessie (API.md §2.1). */
    @PostMapping("/logout")
    public ResponseEntity<Void> logout(@RequestHeader("X-User-Id") String userId,
                                       @RequestHeader(value = "X-Household-Id", required = false) String householdId) {
        authService.logout(userId, householdId);
        return ResponseEntity.noContent().build();
    }

    @GetMapping("/me")
    public UserResponse me(@RequestHeader("X-User-Id") String userId) {
        return authService.me(userId);
    }

    @PatchMapping("/me")
    public UserResponse patchMe(@RequestHeader("X-User-Id") String userId,
                                @Valid @RequestBody PatchMeRequest req) {
        return authService.patchMe(userId, req);
    }

    @PostMapping("/me/password")
    public ResponseEntity<Void> changePassword(@RequestHeader("X-User-Id") String userId,
                                               @Valid @RequestBody ChangePasswordRequest req) {
        authService.changePassword(userId, req);
        return ResponseEntity.noContent().build();
    }

    @GetMapping("/households")
    public List<HouseholdDto> households(@RequestHeader("X-User-Id") String userId,
                                         @RequestHeader(value = "X-Household-Id", required = false) String householdId) {
        return authService.households(userId, householdId);
    }

    /** Retour = login-payload met tokens voor het nieuwe huishouden (API.md §3, v0.1.3). */
    @PostMapping("/households")
    public LoginResponse createHousehold(@RequestHeader("X-User-Id") String userId,
                                         @Valid @RequestBody CreateHouseholdRequest req) {
        return authService.createHousehold(userId, req);
    }

    @PostMapping("/switch")
    public LoginResponse switchHousehold(@RequestHeader("X-User-Id") String userId,
                                         @Valid @RequestBody SwitchRequest req) {
        return authService.switchHousehold(userId, req);
    }

    /**
     * Account verwijderen (API.md §3, v0.1.20): eigenaarschap eerst
     * overdragen ({@code 409 CONFLICT} als dat nog moet), overige
     * lidmaatschappen beëindigen, alle sessies intrekken, account
     * (en eigen huishoudens zonder andere leden) cascade-wissen.
     * Retour {@code 204} — de app is daarna per definitie uitgelogd.
     */
    @DeleteMapping("/account")
    public ResponseEntity<Void> deleteAccount(@RequestHeader("X-User-Id") String userId) {
        accountDeletion.deleteAccount(userId);
        return ResponseEntity.noContent().build();
    }
}
