"""OAuth resource settings for a hosted, single-user MCP pilot."""

from dataclasses import dataclass
import logging
import os
from urllib.parse import urlsplit

import jwt

logger = logging.getLogger(__name__)

SCOPE = "system-app:mcp"
METADATA_PATH = "/.well-known/oauth-protected-resource/mcp"


def _https_url(name: str) -> str:
    value = os.environ[name].strip()
    url = urlsplit(value)
    if (url.scheme != "https" or url.hostname is None or url.username is not None
            or url.query or url.fragment):
        raise ValueError(f"{name} must be an HTTPS URL without credentials, query, or fragment")
    return value


@dataclass
class OAuthResource:
    resource: str
    issuer: str
    subject: str
    keys: jwt.PyJWKClient

    @classmethod
    def from_environment(cls):
        resource = _https_url("MCP_PUBLIC_URL")
        if urlsplit(resource).path != "/mcp":
            raise ValueError("MCP_PUBLIC_URL must end in /mcp")
        subject = os.environ["MCP_OAUTH_SUBJECT"].strip()
        if not subject:
            raise ValueError("MCP_OAUTH_SUBJECT must identify the authorized pilot user")
        jwks = _https_url("MCP_OAUTH_JWKS_URL")
        return cls(resource, _https_url("MCP_OAUTH_ISSUER"), subject,
                   jwt.PyJWKClient(jwks, timeout=5))

    @property
    def origin(self):
        return f"https://{urlsplit(self.resource).netloc}"

    @property
    def metadata(self):
        return {
            "resource": self.resource,
            "authorization_servers": [self.issuer],
            "scopes_supported": [SCOPE],
            "bearer_methods_supported": ["header"],
        }

    def challenge(self, error=None):
        value = f'Bearer resource_metadata="{self.origin}{METADATA_PATH}", scope="{SCOPE}"'
        return value if error is None else f'{value}, error="{error}"'

    def verify(self, token):
        """Return the OAuth error for a rejected token, or None for an authorized caller."""
        try:
            if jwt.get_unverified_header(token).get("alg") != "RS256":
                return "invalid_token"
            key = self.keys.get_signing_key_from_jwt(token)
            claims = jwt.decode(
                token, key.key, algorithms=["RS256"], issuer=self.issuer,
                audience=self.resource, options={"require": ["iss", "aud", "exp", "sub"]},
            )
        except (jwt.PyJWTError, ValueError):
            return "invalid_token"
        if claims["sub"] != self.subject:
            logger.warning("MCP authorization denied: subject_mismatch")
            return "insufficient_scope"
        scopes = claims.get("scope", "")
        if not isinstance(scopes, str) or SCOPE not in scopes.split():
            logger.warning("MCP authorization denied: missing_required_scope")
            return "insufficient_scope"
        return None
