// SPDX-License-Identifier: MIT OR Apache-2.0
// The C3 module against the ids native_c.c and the Zig tests pin. Run
// with `zig build test-c3 -Dc3c=<path to c3c>`.
module fluxion::foundation::id::tests;
import fluxion::foundation::id;
import std::core::test;

// Bytes 0, 1, 2, ... as the C tests' entropy gives them.
fn CInt counting(void* context, char* out, usz length)
{
	char* next = context;
	for (usz i = 0; i < length; i++) out[i] = (*next)++;
	return 0;
}

fn CInt failing(void* context, char* out, usz length) => 1;

fn void abi() @test
{
	assert(id::abi_version() == id::ABI_VERSION);
	assert(id::fx_id_typeid_size() == id::TypeId::size);
}

fn void uuids() @test
{
	char[id::UUID_TEXT] text;
	id::Uuid ns = id::parse("URN:UUID:{6BA7B8109DAD11D180B400C04FD430C8}")!!;
	assert(ns.equals(id::NAMESPACE_DNS));
	id::Uuid named = id::from_name(ns, "www.example.com")!!;
	test::@check(named.format(&text)!! == "2ed6657d-e927-568b-95e1-2665a8aea6a2", "v5");
	test::@check(named.format(&text, true, COMPACT)!! == "2ED6657DE927568B95E12665A8AEA6A2", "compact");
	test::@check(named.format(&text, style: URN)!! == "urn:uuid:2ed6657d-e927-568b-95e1-2665a8aea6a2", "urn");
	assert(named.version() == 5 && named.variant() == RFC);
	test::@error(named.format(text[:35]), id::NO_SPACE);
	test::@error(named.timestamp(), id::NOT_FOUND);
	test::@error(id::parse("f"), id::INVALID_LENGTH);

	char next = 0;
	id::Uuid r = id::random(&counting, &next)!!;
	assert(r.bytes[6] == 0x46 && r.bytes[8] == 0x88);
	assert(r.version() == 4 && r.variant() == RFC);
	test::@error(id::random(&failing), id::ENTROPY);
	// The system's entropy, by default.
	assert(id::random()!!.version() == 4);
}

fn void sortable() @test
{
	id::Clock clock;
	clock.init();
	char next = 0;
	id::Uuid before = clock.next(-100, &counting, &next)!!;
	assert(before.timestamp()!! == 0);
	for (long i = 0; i < 1000; i++)
	{
		id::Uuid u = clock.next(i % 90 - 99, &counting, &next)!!;
		assert(before.compare(u) < 0);
		before = u;
	}
	id::Uuid u = id::sortable(1_700_000_000_000)!!;
	assert(u.version() == 7 && u.timestamp()!! == 1_700_000_000_000);
	id::Uuid c = id::counted({ 1, 2, 3, 4, 5, 6, 7, 8 }, 1_700_000_000_000, 5)!!;
	assert(c.timestamp()!! == 1_700_000_000_000);
}

fn void type_ids() @test
{
	char[id::TYPEID_TEXT] text;
	id::Uuid sample = id::parse("01890a5d-ac96-774b-bcce-b302099a8057")!!;
	id::TypeId t = id::type_id("prefix", sample)!!;
	test::@check(t.format(&text)!! == "prefix_01h455vb4pex5vsknk084sn02q", "spec example");
	test::@check(t.prefix() == "prefix", "prefix");
	test::@check(sample.suffix(&text)!! == "01h455vb4pex5vsknk084sn02q", "suffix");
	assert(id::from_suffix("01h455vb4pex5vsknk084sn02q")!!.equals(sample));

	id::TypeId parsed = id::parse_type_id("db_user_01h455vb4pex5vsknk084sn02q")!!;
	test::@check(parsed.prefix() == "db_user", "underscores in the prefix");
	assert(parsed.uuid.equals(sample) && parsed.has_prefix("db_user"));
	assert(id::parse_kind("prefix_01h455vb4pex5vsknk084sn02q", "prefix")!!.equals(t));
	test::@error(id::parse_kind("prefix_01h455vb4pex5vsknk084sn02q", "other"), id::WRONG_PREFIX);
	test::@error(id::type_id("_asset", sample), id::INVALID_PREFIX);
	test::@error(id::parse_type_id("User_01h455vb4pex5vsknk084sn02q"), id::INVALID_PREFIX);
	test::@error(id::check_prefix("_asset"), id::INVALID_PREFIX);
	test::@error(id::from_suffix("80000000000000000000000000"), id::SUFFIX_OVERFLOW);
	test::@error(id::from_suffix("0000000000000000000000000I"), id::INVALID_CHARACTER);
}

fn void handles() @test
{
	char[32] text;
	test::@check(id::format_handle(id::handle(uint::max, uint::max), &text)!! == "#4294967295v4294967295", "format");
	id::Handle h = id::handle(7, 3);
	assert(id::handle_index(h) == 7 && id::handle_generation(h) == 3);

	id::Slot[2] slots;
	id::Table table;
	table.init(&slots);
	id::Handle a = table.add()!!;
	id::Handle b = table.add()!!;
	test::@error(table.add(), id::NO_SPACE);
	assert(table.contains(a) && table.contains(b));
	table.remove(a)!!;
	assert(!table.contains(a));
	test::@error(table.remove(a), id::NOT_FOUND);
	id::Handle again = table.add()!!;
	assert(id::handle_index(again) == id::handle_index(a) && id::handle_generation(again) == 2);
	usz cursor = 0;
	int seen = 0;
	while (try table.next(&cursor)) seen++;
	assert(seen == 2);
	table.clear()!!;
	assert(table.live == 0);
}
