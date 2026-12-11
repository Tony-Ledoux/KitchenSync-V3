package be.kitchensync.auth.web.dto;

import java.util.List;

/**
 * Response van {@code GET /auth/households/{id}/members} (API.md §3):
 * {@code {members: [...], children: [...]}}.
 */
public record MembersResponse(
        List<MemberDto> members,
        List<ChildDto> children
) {
}
