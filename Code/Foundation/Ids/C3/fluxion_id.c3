// SPDX-License-Identifier: MIT OR Apache-2.0
<*
 Fluxion ID for C3: UUIDs, TypeIDs and generational handles, through the C
 core (../fluxion_id.h). Link the static library (`zig build native` ->
 zig-out/lib/fluxion_id_static.lib or libfluxion_id_static.a) or the shared
 one.

 ```c3
 import fluxion::foundation::id;

 id::Uuid u = id::parse("01890a5d-ac96-774b-bcce-b302099a8057")!;
 id::Uuid v = id::sortable(unix_ms)!;
 char[id::UUID_TEXT] text;
 String s = u.format(&text)!;

 id::TypeId t = id::type_id("user", v)!;
 char[id::TYPEID_TEXT] buffer;
 String typed = t.format(&buffer)!;   // "user_" and 26 characters
 ```

 Random bits come from the system's entropy unless a `RandomFn` is given.
 Every fallible function returns an Optional whose excuse names what the C
 core said: `id::INVALID_CHARACTER`, `id::WRONG_PREFIX` and the rest.
*>
module fluxion::foundation::id;
import std::crypto::entropy;

// ------------------------------------------------------------------- C ABI

const uint ABI_VERSION = 1;
<* The longest a UUID's text is; a TypeID's. *>
const usz UUID_TEXT = 45;
const usz TYPEID_TEXT = 90;
const usz SUFFIX_TEXT = 26;
<* No next free slot. *>
const uint END = uint::max;
const ulong MAX_TIMESTAMP = 0xFFFFFFFFFFFF;

struct Uuid
{
	char[16] bytes;
}

<* The RFC 9562 namespaces for `from_name`. *>
const Uuid NAMESPACE_DNS = { x"6ba7b8109dad11d180b400c04fd430c8" };
const Uuid NAMESPACE_URL = { x"6ba7b8119dad11d180b400c04fd430c8" };
const Uuid NAMESPACE_OID = { x"6ba7b8129dad11d180b400c04fd430c8" };
const Uuid NAMESPACE_X500 = { x"6ba7b8149dad11d180b400c04fd430c8" };

struct TypeId
{
	char[63] prefix_bytes;
	char prefix_len;
	Uuid uuid;
}

<* What makes UUIDv7s that sort in the order they were made. *>
struct Clock
{
	long last_ms;
	uint counter;
	uint reserved;
}

<* Fill every byte; non-zero is failure. *>
alias RandomFn = fn CInt(void* context, char* out, usz length);

struct Slot
{
	uint generation;
	uint next_free;
	uint occupied;
}

<*
 Handles over the caller's slots, which may be any struct holding three
 uint fields at the offsets given (`init` takes `Slot`s). Storage may move
 between calls; grow it on NO_SPACE and set `slots` and `capacity` again.
*>
struct Table
{
	void* slots;
	usz capacity;
	usz count;
	usz stride;
	usz generation_offset;
	usz next_offset;
	usz occupied_offset;
	usz live;
	uint first_free;
}

constset Style : uint
{
	DASHED = 0,
	COMPACT,
	URN,
}

constset Variant : uint
{
	NCS = 0,
	RFC,
	MICROSOFT,
	RESERVED,
}

extern fn uint fx_id_abi_version();
extern fn usz fx_id_typeid_size();
extern fn CInt fx_id_uuid_parse(Uuid* out, char* text, usz length);
extern fn CInt fx_id_uuid_format(char* out, usz capacity, Uuid* id, uint upper, Style style, usz* written);
extern fn CInt fx_id_uuid_random(Uuid* out, RandomFn random, void* context);
extern fn CInt fx_id_uuid_sortable(Uuid* out, RandomFn random, void* context, long unix_ms);
extern fn CInt fx_id_uuid_counted(Uuid* out, char* tail, long unix_ms, uint counter);
extern fn void fx_id_clock_init(Clock* clock);
extern fn CInt fx_id_clock_next(Clock* clock, Uuid* out, RandomFn random, void* context, long unix_ms);
extern fn CInt fx_id_uuid_from_name(Uuid* out, Uuid* namespace_id, char* name, usz length);
extern fn uint fx_id_uuid_version(Uuid* id);
extern fn Variant fx_id_uuid_variant(Uuid* id);
extern fn CInt fx_id_uuid_timestamp(Uuid* id, long* milliseconds);
extern fn CInt fx_id_uuid_compare(Uuid* a, Uuid* b);
extern fn ulong fx_id_uuid_hash(Uuid* id);
extern fn CInt fx_id_base32_encode(char* out, usz capacity, Uuid* id);
extern fn CInt fx_id_base32_decode(Uuid* out, char* text, usz length);
extern fn CInt fx_id_prefix_check(char* prefix, usz length);
extern fn CInt fx_id_typeid_init(TypeId* out, char* prefix, usz length, Uuid* uuid);
extern fn CInt fx_id_typeid_parse(TypeId* out, char* text, usz length);
extern fn CInt fx_id_typeid_parse_kind(TypeId* out, char* text, usz length, char* prefix, usz prefix_length);
extern fn CInt fx_id_typeid_format(char* out, usz capacity, TypeId* id, usz* written);
extern fn CInt fx_id_typeid_has_prefix(TypeId* id, char* prefix, usz length);
extern fn CInt fx_id_typeid_compare(TypeId* a, TypeId* b);
extern fn ulong fx_id_typeid_hash(TypeId* id);
extern fn ulong fx_id_handle_make(uint index, uint generation);
extern fn uint fx_id_handle_index(ulong handle);
extern fn uint fx_id_handle_generation(ulong handle);
extern fn CInt fx_id_handle_format(char* out, usz capacity, ulong handle, usz* written);
extern fn void fx_id_table_init(Table* table, Slot* slots, usz capacity);
extern fn CInt fx_id_table_add(Table* table, ulong* handle);
extern fn CInt fx_id_table_contains(Table* table, ulong handle);
extern fn CInt fx_id_table_remove(Table* table, ulong handle);
extern fn CInt fx_id_table_clear(Table* table);
extern fn CInt fx_id_table_next(Table* table, usz* cursor, ulong* handle);

// ------------------------------------------------------------------ status

excuse
{
	INVALID_ARGUMENT,
	INVALID_CHARACTER,
	INVALID_LENGTH,
	NO_SPACE,
	PREFIX_TOO_LONG,
	INVALID_PREFIX,
	INVALID_SUFFIX,
	SUFFIX_OVERFLOW,
	WRONG_PREFIX,
	ENTROPY,
	EXHAUSTED,
	NOT_FOUND,
}

<* The excuse for a non-zero fx_id_status. *>
fn fault status_fault(CInt status)
{
	switch (status)
	{
		case 2: return INVALID_CHARACTER;
		case 3: return INVALID_LENGTH;
		case 4: return NO_SPACE;
		case 5: return PREFIX_TOO_LONG;
		case 6: return INVALID_PREFIX;
		case 7: return INVALID_SUFFIX;
		case 8: return SUFFIX_OVERFLOW;
		case 9: return WRONG_PREFIX;
		case 10: return ENTROPY;
		case 11: return EXHAUSTED;
		case 12: return NOT_FOUND;
		default: return INVALID_ARGUMENT;
	}
}

macro void? check(CInt status) @local
{
	if (status != 0) return status_fault(status)~;
}

fn uint abi_version() => fx_id_abi_version();

<* The system's entropy, as a RandomFn. *>
fn CInt system_random(void* context, char* out, usz length)
{
	return @ok(entropy::fill(out[:length])) ? 0 : 1;
}

// ------------------------------------------------------------------- UUID

<* Dashed, compact, braced or `urn:uuid:`, either case. *>
fn Uuid? parse(String text)
{
	Uuid u;
	check(fx_id_uuid_parse(&u, text.ptr, text.len))!;
	return u;
}

<* Version 4. *>
fn Uuid? random(RandomFn source = &system_random, void* context = null)
{
	Uuid u;
	check(fx_id_uuid_random(&u, source, context))!;
	return u;
}

<* Version 7 at `unix_ms`, the rest random. *>
fn Uuid? sortable(long unix_ms, RandomFn source = &system_random, void* context = null)
{
	Uuid u;
	check(fx_id_uuid_sortable(&u, source, context, unix_ms))!;
	return u;
}

<* Version 7 from its parts: a 12-bit counter and 8 bytes of tail. *>
fn Uuid? counted(char[8] tail, long unix_ms, uint counter)
{
	Uuid u;
	check(fx_id_uuid_counted(&u, &tail[0], unix_ms, counter))!;
	return u;
}

<* Version 5: SHA-1 of a namespace and a name. *>
fn Uuid? from_name(Uuid namespace_id, char[] name)
{
	Uuid u;
	check(fx_id_uuid_from_name(&u, &namespace_id, name.ptr, name.len))!;
	return u;
}

<* A UUID from its 26-character TypeID suffix. *>
fn Uuid? from_suffix(String text)
{
	Uuid u;
	check(fx_id_base32_decode(&u, text.ptr, text.len))!;
	return u;
}

<* The text, written into `buffer` (UUID_TEXT is always enough). *>
fn String? Uuid.format(&self, char[] buffer, bool upper = false, Style style = DASHED)
{
	usz n;
	check(fx_id_uuid_format(buffer.ptr, buffer.len, self, upper ? 1 : 0, style, &n))!;
	return (String)buffer[:n];
}

<* The 26-character TypeID suffix, written into `buffer`. *>
fn String? Uuid.suffix(&self, char[] buffer)
{
	check(fx_id_base32_encode(buffer.ptr, buffer.len, self))!;
	return (String)buffer[:SUFFIX_TEXT];
}

fn uint Uuid.version(&self) => fx_id_uuid_version(self);
fn Variant Uuid.variant(&self) => fx_id_uuid_variant(self);
<*
 A version 7's milliseconds.
 @return? NOT_FOUND
*>
fn long? Uuid.timestamp(&self)
{
	long ms;
	check(fx_id_uuid_timestamp(self, &ms))!;
	return ms;
}
fn int Uuid.compare(&self, Uuid other) => fx_id_uuid_compare(self, &other);
fn bool Uuid.equals(&self, Uuid other) => fx_id_uuid_compare(self, &other) == 0;
fn ulong Uuid.hash(&self) => fx_id_uuid_hash(self);

fn void Clock.init(&self) => fx_id_clock_init(self);
<* The next version 7, after every one this clock made, however `unix_ms` moves. *>
fn Uuid? Clock.next(&self, long unix_ms, RandomFn source = &system_random, void* context = null)
{
	Uuid u;
	check(fx_id_clock_next(self, &u, source, context, unix_ms))!;
	return u;
}

// ----------------------------------------------------------------- TypeID

<* Whether `prefix` may start a TypeID. *>
fn void? check_prefix(String prefix) => check(fx_id_prefix_check(prefix.ptr, prefix.len));

fn TypeId? type_id(String prefix, Uuid uuid)
{
	TypeId t;
	check(fx_id_typeid_init(&t, prefix.ptr, prefix.len, &uuid))!;
	return t;
}

fn TypeId? parse_type_id(String text)
{
	TypeId t;
	check(fx_id_typeid_parse(&t, text.ptr, text.len))!;
	return t;
}

<*
 A TypeID that must have `prefix`.
 @return? WRONG_PREFIX
*>
fn TypeId? parse_kind(String text, String prefix)
{
	TypeId t;
	check(fx_id_typeid_parse_kind(&t, text.ptr, text.len, prefix.ptr, prefix.len))!;
	return t;
}

fn String TypeId.prefix(&self) => (String)self.prefix_bytes[:self.prefix_len];
<* The text, written into `buffer` (TYPEID_TEXT is always enough). *>
fn String? TypeId.format(&self, char[] buffer)
{
	usz n;
	check(fx_id_typeid_format(buffer.ptr, buffer.len, self, &n))!;
	return (String)buffer[:n];
}
fn bool TypeId.has_prefix(&self, String prefix) => fx_id_typeid_has_prefix(self, prefix.ptr, prefix.len) != 0;
fn int TypeId.compare(&self, TypeId other) => fx_id_typeid_compare(self, &other);
fn bool TypeId.equals(&self, TypeId other) => fx_id_typeid_compare(self, &other) == 0;
fn ulong TypeId.hash(&self) => fx_id_typeid_hash(self);

// ---------------------------------------------------------------- handles

<* An index and a generation in one 64-bit handle. *>
alias Handle = ulong;

fn Handle handle(uint index, uint generation) => fx_id_handle_make(index, generation);
fn uint handle_index(Handle h) => fx_id_handle_index(h);
fn uint handle_generation(Handle h) => fx_id_handle_generation(h);
<* `#index` `v` `generation`, written into `buffer`. *>
fn String? format_handle(Handle h, char[] buffer)
{
	usz n;
	check(fx_id_handle_format(buffer.ptr, buffer.len, h, &n))!;
	return (String)buffer[:n];
}

fn void Table.init(&self, Slot[] slots) => fx_id_table_init(self, slots.ptr, slots.len);
<*
 A new live handle.
 @return? NO_SPACE
*>
fn Handle? Table.add(&self)
{
	Handle h;
	check(fx_id_table_add(self, &h))!;
	return h;
}
fn bool Table.contains(&self, Handle h) => fx_id_table_contains(self, h) != 0;
<* @return? NOT_FOUND *>
fn void? Table.remove(&self, Handle h) => check(fx_id_table_remove(self, h));
fn void? Table.clear(&self) => check(fx_id_table_clear(self));
<*
 The live handle at or after `*cursor`, moving it on; NOT_FOUND at the end.
*>
fn Handle? Table.next(&self, usz* cursor)
{
	Handle h;
	check(fx_id_table_next(self, cursor, &h))!;
	return h;
}
