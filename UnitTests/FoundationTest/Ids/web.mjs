// SPDX-License-Identifier: MIT OR Apache-2.0
import { loadId } from '../../../web/fluxion_id.mjs';
export async function testIdWasm(bytes) {
    const lib = await loadId(bytes);
    const c = lib.exports;
    const p = lib.allocate(512);
    const text = new TextEncoder();
    const read = (at, n) => new TextDecoder().decode(lib.memory().subarray(at, at + n));
    const require = condition => { if (!condition) throw new Error('ID WebAssembly assertion failed'); };
    const check = status => require(status === 0);
    const view = () => new DataView(c.memory.buffer);
    const input = '6ba7b810-9dad-11d1-80b4-00c04fd430c8';
    lib.memory().set(text.encode(input), p + 128);
    check(c.fx_id_uuid_parse(p, p + 128, input.length));
    lib.memory().set(text.encode('www.example.com'), p + 128);
    check(c.fx_id_uuid_from_name(p + 16, p, p + 128, 15));
    check(c.fx_id_uuid_format(p + 128, 90, p + 16, 0, 0, p + 240));
    require(view().getUint32(p + 240, true) === 36 && read(p + 128, 36) === '2ed6657d-e927-568b-95e1-2665a8aea6a2');
    check(c.fx_id_web_uuid_random(p)); require(c.fx_id_uuid_version(p) === 4 && c.fx_id_uuid_variant(p) === 1);
    check(c.fx_id_web_uuid_sortable(p, 1700000000000n)); check(c.fx_id_uuid_timestamp(p, p + 240)); require(view().getBigInt64(p + 240, true) === 1700000000000n);
    c.fx_id_clock_init(p + 32); check(c.fx_id_web_clock_next(p + 32, p, -10n));
    for (let i = 0; i < 5000; ++i) {
        lib.memory().copyWithin(p + 16, p, p + 16);
        check(c.fx_id_web_clock_next(p + 32, p, -9n)); require(c.fx_id_uuid_compare(p + 16, p) < 0);
    }
    lib.memory().set(text.encode('asset'), p + 128); check(c.fx_id_typeid_init(p + 48, p + 128, 5, p));
    check(c.fx_id_typeid_format(p + 128, 90, p + 48, p + 240)); const n = view().getUint32(p + 240, true);
    check(c.fx_id_typeid_parse(p + 256, p + 128, n)); require(c.fx_id_typeid_compare(p + 48, p + 256) === 0);
    require(c.fx_id_typeid_hash(p + 48) === c.fx_id_typeid_hash(p + 256));
    // wasm32 table layout: pointer, seven size_t fields, u32 first_free.
    c.fx_id_table_init(p + 352, p + 400, 4);
    check(c.fx_id_table_add(p + 352, p + 240)); const old = view().getBigUint64(p + 240, true);
    check(c.fx_id_table_remove(p + 352, old)); require(c.fx_id_table_contains(p + 352, old) === 0);
    check(c.fx_id_table_add(p + 352, p + 240)); require(view().getBigUint64(p + 240, true) !== old);
    lib.free(p); console.log('Standalone ID WASM: UUID, TypeID, clock, entropy and handles passed');
}
if (typeof process !== 'undefined' && process.argv[1]?.endsWith('web.mjs')) {
    const { readFile } = await import('node:fs/promises');
    await testIdWasm(await readFile(process.argv[2]));
}
