#!/usr/bin/env python3
"""Generate Swift Codable models from ``docs/openapi.json``.

Covers the REQUEST-side (and any explicitly-typed response-side) schemas
under ``components.schemas`` -- i.e. exactly what payment-api's Pydantic
models actually describe. It intentionally does NOT invent models for
endpoints that return a plain, untyped ``dict`` (most GET/list endpoints as
of this writing -- see ``Stevaris/Core/Models/APIModels.swift``, which is
hand-authored against the actual route/service source for those, with a
comment at each one pointing back at its backend source of truth). Adding a
``response_model=...`` to one of those routes is the real fix -- once that
lands, re-running this script picks the new schema up automatically and the
hand-authored twin in APIModels.swift can be deleted.

Usage (re-run any time ``docs/openapi.json`` changes -- e.g. after adding a
route or changing a Pydantic schema):

    python3 ios/Scripts/generate_openapi_models.py

Regenerates ``ios/Stevaris/Core/Models/Generated/GeneratedAPIModels.swift``
in place. Do not hand-edit that file -- it is overwritten on every run.
"""
from __future__ import annotations

import datetime
import json
import pathlib
import sys

REPO_ROOT = pathlib.Path(__file__).resolve().parents[2]
OPENAPI_PATH = REPO_ROOT / "docs" / "openapi.json"
OUTPUT_PATH = (
    pathlib.Path(__file__).resolve().parent.parent
    / "Stevaris" / "Core" / "Models" / "Generated" / "GeneratedAPIModels.swift"
)

_SWIFT_KEYWORDS = {
    "self", "Self", "Type", "default", "in", "for", "class", "struct",
    "enum", "protocol", "extension", "import", "func", "var", "let",
    "case", "operator", "where", "guard", "repeat", "public", "private",
}


def _pascal(name: str) -> str:
    return "".join(part.capitalize() for part in name.replace("-", "_").split("_") if part)


def _camel(name: str) -> str:
    p = _pascal(name)
    return p[0].lower() + p[1:] if p else p


def _swift_identifier(name: str) -> str:
    ident = _camel(name)
    if ident and ident[0].isdigit():
        # Swift identifiers can't start with a digit even when backtick-escaped
        # (e.g. enum value "24_7" -> camelCase "247"). Prefix with an
        # underscore rather than guessing a semantic name.
        ident = f"_{ident}"
    return f"`{ident}`" if ident in _SWIFT_KEYWORDS else ident


def _resolve_ref(ref: str) -> str:
    # "#/components/schemas/Foo" -> "Foo"
    return ref.rsplit("/", 1)[-1]


class SwiftEmitter:
    def __init__(self, schemas: dict):
        self.schemas = schemas
        self.enum_blocks: dict[str, str] = {}
        self.struct_blocks: dict[str, str] = {}

    def type_for(self, schema: dict, *, context_name: str, field_name: str) -> str:
        """Return a Swift type expression for an OpenAPI (sub-)schema.

        Handles the Pydantic-v2 "Optional[X] = None" shape, which OpenAPI
        represents as ``{"anyOf": [<X's schema>, {"type": "null"}]}`` rather
        than a top-level ``nullable`` flag.
        """
        if "$ref" in schema:
            return self._named_type(_resolve_ref(schema["$ref"]))

        any_of = schema.get("anyOf") or schema.get("oneOf")
        if any_of:
            non_null = [s for s in any_of if s.get("type") != "null"]
            is_optional = len(non_null) != len(any_of)
            if len(non_null) == 1:
                inner = self.type_for(non_null[0], context_name=context_name, field_name=field_name)
            else:
                # A genuine union of >1 non-null branch: no direct Swift
                # equivalent worth generating here -- fall back to a
                # permissive JSON value rather than guessing wrong.
                inner = "JSONValue"
            return f"{inner}?" if is_optional else inner

        schema_type = schema.get("type")
        if schema_type == "string":
            if "enum" in schema:
                return self._inline_enum(schema, context_name, field_name)
            return "String"
        if schema_type == "integer":
            return "Int"
        if schema_type == "number":
            return "Double"
        if schema_type == "boolean":
            return "Bool"
        if schema_type == "array":
            items = schema.get("items")
            item_type = self.type_for(items, context_name=context_name,
                                      field_name=field_name) if items else "JSONValue"
            return f"[{item_type}]"
        if schema_type == "object" or schema.get("properties"):
            # Anonymous nested object (none in this API today) -- represent
            # permissively rather than emitting a throwaway nested type.
            return "[String: JSONValue]"
        return "JSONValue"

    def _named_type(self, name: str) -> str:
        # `name` here is a components.schemas KEY -- i.e. a Pydantic class
        # name (already valid PascalCase, e.g. "AuthorizeRequest",
        # "ChargerUseCase") -- use it verbatim. Only snake_case-derived
        # names (property/context names elsewhere in this file) need
        # `_pascal`'s per-word capitalize(); running a schema name like
        # "ChargerUseCase" (no underscores) through capitalize() would
        # lowercase everything after the first letter ("Chargerusecase").
        schema = self.schemas.get(name)
        if schema is None:
            return "JSONValue"
        if "enum" in schema and schema.get("type") == "string":
            self._emit_enum(name, schema)
            return name
        if schema.get("type") == "object" or "properties" in schema:
            self._emit_struct(name, schema)
            return name
        return self.type_for(schema, context_name=name, field_name=name)

    def _inline_enum(self, schema: dict, context_name: str, field_name: str) -> str:
        # An inline (non-$ref) string enum -- none in this API today, but
        # handled for forward-compatibility. Named after its context so two
        # different inline enums never collide.
        name = f"{context_name}{_pascal(field_name)}"
        self._emit_enum(name, schema)
        return _pascal(name)

    def _emit_enum(self, name: str, schema: dict) -> None:
        pascal = name
        if pascal in self.enum_blocks:
            return
        cases = schema.get("enum", [])
        # nonisolated -- see APIModels.swift's file-header comment (same
        # rationale: a request/response DTO must not silently pick up
        # MainActor isolation from a target's SWIFT_DEFAULT_ACTOR_ISOLATION
        # default, or its Decodable conformance can't satisfy Page<Item>'s
        # `Item: Codable & Sendable` constraint).
        lines = [f"nonisolated public enum {pascal}: String, Codable, CaseIterable, Sendable {{"]
        for c in cases:
            lines.append(f"    case {_swift_identifier(str(c))} = \"{c}\"")
        lines.append("}")
        self.enum_blocks[pascal] = "\n".join(lines)

    def _emit_struct(self, name: str, schema: dict) -> None:
        pascal = name
        if pascal in self.struct_blocks:
            return
        # Reserve the name before recursing so a self/mutually-referential
        # schema can't cause infinite recursion.
        self.struct_blocks[pascal] = ""

        properties: dict = schema.get("properties", {})
        required = set(schema.get("required", []))
        fields = []
        for prop_name, prop_schema in properties.items():
            swift_type = self.type_for(prop_schema, context_name=pascal, field_name=prop_name)
            is_required = prop_name in required and not swift_type.endswith("?")
            if not is_required and not swift_type.endswith("?"):
                swift_type += "?"
            fields.append((prop_name, swift_type, is_required))

        # nonisolated -- see the enum branch above / APIModels.swift's file
        # header for why every generated DTO needs this explicitly.
        lines = [f"nonisolated public struct {pascal}: Codable, Sendable, Equatable {{"]
        for prop_name, swift_type, _ in fields:
            lines.append(f"    public let {_swift_identifier(prop_name)}: {swift_type}")
        if fields:
            lines.append("")
            lines.append("    public enum CodingKeys: String, CodingKey {")
            for prop_name, _, _ in fields:
                ident = _swift_identifier(prop_name)
                lines.append(f"        case {ident} = \"{prop_name}\"")
            lines.append("    }")
        lines.append("")
        # Memberwise init (Codable's synthesized one is internal-only by
        # default; this app's models cross a module-ish boundary in tests).
        lines.append("    public init(")
        lines.append(",\n".join(
            f"        {_swift_identifier(n)}: {t}" for n, t, _ in fields
        ))
        lines.append("    ) {")
        for prop_name, _, _ in fields:
            ident = _swift_identifier(prop_name)
            lines.append(f"        self.{ident} = {ident}")
        lines.append("    }")
        lines.append("}")
        self.struct_blocks[pascal] = "\n".join(lines)


# Schemas that exist purely for FastAPI's own machinery (validation-error
# shape) rather than describing this API's actual request/response bodies.
# payment-api never surfaces these verbatim to a client -- every error goes
# through the `{"error": {...}}` envelope in app/api/errors.py instead (see
# APIError.swift) -- so generating Swift twins for them would be dead code.
_SKIP_SCHEMAS = {"ValidationError", "HTTPValidationError"}

# Operator/back-office-only request schemas (`/v1/ops/*`). Out of scope for
# the consumer app this codegen feeds -- skip to keep generated output
# focused on what Stevaris actually calls.
_SKIP_SCHEMAS |= {
    "CatalogUpsertRequest", "TariffCreateRequest", "TariffUpdateRequest",
    # routes_ops.py's site create/update/bulk-upsert -- like CatalogUpsertRequest
    # above, these also nest `opening_hours`, which (via `_named_type`'s $ref
    # traversal) re-emits OpeningHours even though it's in _SKIP_SCHEMAS below --
    # the top-level skip-loop only stops these three from being emitted as
    # top-level structs THEMSELVES, it doesn't stop them from pulling in
    # schemas they reference. Must skip the referrers too, not just OpeningHours.
    "SiteCreateRequest", "SiteUpdateRequest", "SiteBulkUpsertRequest",
}

# FastAPI/Pydantic lists every model reachable from *any* route as its own
# top-level components.schemas entry, even when its only referrer is itself
# skipped above. OpeningHours is only ever nested inside the (skipped, ops-
# only) CatalogUpsertRequest -- the consumer-facing GET response side is
# untyped (see module docstring) and already has a hand-authored decode-only
# twin in APIModels.swift. Skip it here too, or it collides with that twin.
_SKIP_SCHEMAS |= {"OpeningHours"}


def main() -> int:
    if not OPENAPI_PATH.exists():
        print(f"error: {OPENAPI_PATH} not found -- run this from a checkout that contains docs/openapi.json "
              f"with docs/openapi.json regenerated (see that file's own generation note).",
              file=sys.stderr)
        return 1

    spec = json.loads(OPENAPI_PATH.read_text())
    schemas = spec.get("components", {}).get("schemas", {})

    emitter = SwiftEmitter(schemas)
    for name in schemas:
        if name in _SKIP_SCHEMAS:
            continue
        emitter._named_type(name)

    header = f"""// GENERATED FILE -- DO NOT EDIT BY HAND.
//
// Produced by ios/Scripts/generate_openapi_models.py from
// docs/openapi.json (spec version: {spec.get('info', {}).get('version', 'unknown')}).
// Re-run that script after any backend API/schema change and commit the
// diff -- do not hand-patch this file, the next run will silently discard
// hand edits.
//
// Generated: {datetime.datetime.now(datetime.timezone.utc).isoformat()}

import Foundation

/// Permissive fallback for OpenAPI shapes this generator can't map to a
/// concrete Swift type yet (untyped `additionalProperties`, a >1-branch
/// `anyOf` union, ...). Decodes/encodes any JSON value without crashing;
/// prefer a concrete generated/hand-authored type wherever one exists.
///
/// `nonisolated` -- see APIModels.swift's file-header comment: DTOs must
/// not inherit MainActor isolation from a target's default-actor-isolation
/// build setting, or their Decodable conformance can't satisfy
/// `Page<Item: Codable & Sendable>`'s generic constraint.
nonisolated public enum JSONValue: Codable, Sendable, Equatable {{
    case string(String)
    case number(Double)
    case bool(Bool)
    case object([String: JSONValue])
    case array([JSONValue])
    case null

    public init(from decoder: Decoder) throws {{
        let c = try decoder.singleValueContainer()
        if c.decodeNil() {{ self = .null; return }}
        if let v = try? c.decode(Bool.self) {{ self = .bool(v); return }}
        if let v = try? c.decode(Double.self) {{ self = .number(v); return }}
        if let v = try? c.decode(String.self) {{ self = .string(v); return }}
        if let v = try? c.decode([String: JSONValue].self) {{ self = .object(v); return }}
        if let v = try? c.decode([JSONValue].self) {{ self = .array(v); return }}
        self = .null
    }}

    public func encode(to encoder: Encoder) throws {{
        var c = encoder.singleValueContainer()
        switch self {{
        case .string(let v): try c.encode(v)
        case .number(let v): try c.encode(v)
        case .bool(let v): try c.encode(v)
        case .object(let v): try c.encode(v)
        case .array(let v): try c.encode(v)
        case .null: try c.encodeNil()
        }}
    }}

    // Written by hand rather than derived: the compiler-synthesized `==` for
    // an enum can end up inheriting MainActor isolation from a target's
    // default-actor-isolation build setting even though the type itself is
    // `nonisolated`, which trips "Main actor-isolated conformance ... cannot
    // be used in nonisolated context" wherever `Page<Item>`/other generics
    // require `Equatable` from a nonisolated context. An explicit
    // `nonisolated` operator has no such ambiguity.
    nonisolated public static func == (lhs: JSONValue, rhs: JSONValue) -> Bool {{
        switch (lhs, rhs) {{
        case (.string(let a), .string(let b)): return a == b
        case (.number(let a), .number(let b)): return a == b
        case (.bool(let a), .bool(let b)): return a == b
        case (.object(let a), .object(let b)): return a == b
        case (.array(let a), .array(let b)): return a == b
        case (.null, .null): return true
        default: return false
        }}
    }}
}}
"""

    blocks = list(emitter.enum_blocks.values()) + list(emitter.struct_blocks.values())
    content = header + "\n\n" + "\n\n".join(blocks) + "\n"

    OUTPUT_PATH.parent.mkdir(parents=True, exist_ok=True)
    OUTPUT_PATH.write_text(content)
    print(f"Wrote {OUTPUT_PATH} ({len(emitter.struct_blocks)} structs, "
          f"{len(emitter.enum_blocks)} enums)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
