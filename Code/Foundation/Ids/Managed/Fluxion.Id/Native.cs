// SPDX-License-Identifier: MIT OR Apache-2.0
using System.Runtime.CompilerServices;
using System.Runtime.InteropServices;
namespace Fluxion.Id;

internal static unsafe partial class Native
{
    internal const string Library = "fluxion_id";
    [StructLayout(LayoutKind.Sequential)] internal struct Uuid { internal ulong A, B; }
    [StructLayout(LayoutKind.Sequential)] internal struct TypeId { internal fixed byte Prefix[63]; internal byte Length; internal Uuid Uuid; }
    [StructLayout(LayoutKind.Sequential)] internal struct Clock { internal long LastMs; internal uint Counter, Reserved; }
    [StructLayout(LayoutKind.Sequential)] internal struct Slot { internal uint Generation, Next, Occupied; }
    [StructLayout(LayoutKind.Sequential)] internal struct Table { internal void* Slots; internal nuint Capacity, Count, Stride, GenerationOffset, NextOffset, OccupiedOffset, Live; internal uint FirstFree; }
    [LibraryImport(Library, EntryPoint = "fx_id_abi_version")]
    [UnmanagedCallConv(CallConvs = [typeof(CallConvCdecl)])]
    internal static partial uint fx_id_abi_version();
    [LibraryImport(Library, EntryPoint = "fx_id_typeid_size")]
    [UnmanagedCallConv(CallConvs = [typeof(CallConvCdecl)])]
    internal static partial nuint fx_id_typeid_size();
    [LibraryImport(Library, EntryPoint = "fx_id_uuid_parse")]
    [UnmanagedCallConv(CallConvs = [typeof(CallConvCdecl)])]
    internal static partial int fx_id_uuid_parse(Uuid* @out, byte* text, nuint length);
    [LibraryImport(Library, EntryPoint = "fx_id_uuid_format")]
    [UnmanagedCallConv(CallConvs = [typeof(CallConvCdecl)])]
    internal static partial int fx_id_uuid_format(byte* @out, nuint capacity, Uuid* id, uint upper, uint style, nuint* written);
    [LibraryImport(Library, EntryPoint = "fx_id_uuid_random")]
    [UnmanagedCallConv(CallConvs = [typeof(CallConvCdecl)])]
    internal static partial int fx_id_uuid_random(Uuid* @out, nint random, void* context);
    [LibraryImport(Library, EntryPoint = "fx_id_uuid_sortable")]
    [UnmanagedCallConv(CallConvs = [typeof(CallConvCdecl)])]
    internal static partial int fx_id_uuid_sortable(Uuid* @out, nint random, void* context, long unix_ms);
    [LibraryImport(Library, EntryPoint = "fx_id_uuid_counted")]
    [UnmanagedCallConv(CallConvs = [typeof(CallConvCdecl)])]
    internal static partial int fx_id_uuid_counted(Uuid* @out, byte* tail, long unix_ms, uint counter);
    [LibraryImport(Library, EntryPoint = "fx_id_clock_init")]
    [UnmanagedCallConv(CallConvs = [typeof(CallConvCdecl)])]
    internal static partial void fx_id_clock_init(Clock* clock);
    [LibraryImport(Library, EntryPoint = "fx_id_clock_next")]
    [UnmanagedCallConv(CallConvs = [typeof(CallConvCdecl)])]
    internal static partial int fx_id_clock_next(Clock* clock, Uuid* @out, nint random, void* context, long unix_ms);
    [LibraryImport(Library, EntryPoint = "fx_id_uuid_from_name")]
    [UnmanagedCallConv(CallConvs = [typeof(CallConvCdecl)])]
    internal static partial int fx_id_uuid_from_name(Uuid* @out, Uuid* namespace_id, byte* name, nuint length);
    [LibraryImport(Library, EntryPoint = "fx_id_uuid_version")]
    [UnmanagedCallConv(CallConvs = [typeof(CallConvCdecl)])]
    internal static partial uint fx_id_uuid_version(Uuid* id);
    [LibraryImport(Library, EntryPoint = "fx_id_uuid_variant")]
    [UnmanagedCallConv(CallConvs = [typeof(CallConvCdecl)])]
    internal static partial uint fx_id_uuid_variant(Uuid* id);
    [LibraryImport(Library, EntryPoint = "fx_id_uuid_timestamp")]
    [UnmanagedCallConv(CallConvs = [typeof(CallConvCdecl)])]
    internal static partial int fx_id_uuid_timestamp(Uuid* id, long* milliseconds);
    [LibraryImport(Library, EntryPoint = "fx_id_uuid_compare")]
    [UnmanagedCallConv(CallConvs = [typeof(CallConvCdecl)])]
    internal static partial int fx_id_uuid_compare(Uuid* a, Uuid* b);
    [LibraryImport(Library, EntryPoint = "fx_id_uuid_hash")]
    [UnmanagedCallConv(CallConvs = [typeof(CallConvCdecl)])]
    internal static partial ulong fx_id_uuid_hash(Uuid* id);
    [LibraryImport(Library, EntryPoint = "fx_id_base32_encode")]
    [UnmanagedCallConv(CallConvs = [typeof(CallConvCdecl)])]
    internal static partial int fx_id_base32_encode(byte* @out, nuint capacity, Uuid* id);
    [LibraryImport(Library, EntryPoint = "fx_id_base32_decode")]
    [UnmanagedCallConv(CallConvs = [typeof(CallConvCdecl)])]
    internal static partial int fx_id_base32_decode(Uuid* @out, byte* text, nuint length);
    [LibraryImport(Library, EntryPoint = "fx_id_prefix_check")]
    [UnmanagedCallConv(CallConvs = [typeof(CallConvCdecl)])]
    internal static partial int fx_id_prefix_check(byte* prefix, nuint length);
    [LibraryImport(Library, EntryPoint = "fx_id_typeid_init")]
    [UnmanagedCallConv(CallConvs = [typeof(CallConvCdecl)])]
    internal static partial int fx_id_typeid_init(TypeId* @out, byte* prefix, nuint length, Uuid* uuid);
    [LibraryImport(Library, EntryPoint = "fx_id_typeid_parse")]
    [UnmanagedCallConv(CallConvs = [typeof(CallConvCdecl)])]
    internal static partial int fx_id_typeid_parse(TypeId* @out, byte* text, nuint length);
    [LibraryImport(Library, EntryPoint = "fx_id_typeid_parse_kind")]
    [UnmanagedCallConv(CallConvs = [typeof(CallConvCdecl)])]
    internal static partial int fx_id_typeid_parse_kind(TypeId* @out, byte* text, nuint length, byte* prefix, nuint prefix_length);
    [LibraryImport(Library, EntryPoint = "fx_id_typeid_format")]
    [UnmanagedCallConv(CallConvs = [typeof(CallConvCdecl)])]
    internal static partial int fx_id_typeid_format(byte* @out, nuint capacity, TypeId* id, nuint* written);
    [LibraryImport(Library, EntryPoint = "fx_id_typeid_has_prefix")]
    [UnmanagedCallConv(CallConvs = [typeof(CallConvCdecl)])]
    internal static partial int fx_id_typeid_has_prefix(TypeId* id, byte* prefix, nuint length);
    [LibraryImport(Library, EntryPoint = "fx_id_typeid_compare")]
    [UnmanagedCallConv(CallConvs = [typeof(CallConvCdecl)])]
    internal static partial int fx_id_typeid_compare(TypeId* a, TypeId* b);
    [LibraryImport(Library, EntryPoint = "fx_id_typeid_hash")]
    [UnmanagedCallConv(CallConvs = [typeof(CallConvCdecl)])]
    internal static partial ulong fx_id_typeid_hash(TypeId* id);
    [LibraryImport(Library, EntryPoint = "fx_id_handle_make")]
    [UnmanagedCallConv(CallConvs = [typeof(CallConvCdecl)])]
    internal static partial ulong fx_id_handle_make(uint index, uint generation);
    [LibraryImport(Library, EntryPoint = "fx_id_handle_index")]
    [UnmanagedCallConv(CallConvs = [typeof(CallConvCdecl)])]
    internal static partial uint fx_id_handle_index(ulong handle);
    [LibraryImport(Library, EntryPoint = "fx_id_handle_generation")]
    [UnmanagedCallConv(CallConvs = [typeof(CallConvCdecl)])]
    internal static partial uint fx_id_handle_generation(ulong handle);
    [LibraryImport(Library, EntryPoint = "fx_id_handle_format")]
    [UnmanagedCallConv(CallConvs = [typeof(CallConvCdecl)])]
    internal static partial int fx_id_handle_format(byte* @out, nuint capacity, ulong handle, nuint* written);
    [LibraryImport(Library, EntryPoint = "fx_id_table_init")]
    [UnmanagedCallConv(CallConvs = [typeof(CallConvCdecl)])]
    internal static partial void fx_id_table_init(Table* table, Slot* slots, nuint capacity);
    [LibraryImport(Library, EntryPoint = "fx_id_table_add")]
    [UnmanagedCallConv(CallConvs = [typeof(CallConvCdecl)])]
    internal static partial int fx_id_table_add(Table* table, ulong* handle);
    [LibraryImport(Library, EntryPoint = "fx_id_table_contains")]
    [UnmanagedCallConv(CallConvs = [typeof(CallConvCdecl)])]
    internal static partial int fx_id_table_contains(Table* table, ulong handle);
    [LibraryImport(Library, EntryPoint = "fx_id_table_remove")]
    [UnmanagedCallConv(CallConvs = [typeof(CallConvCdecl)])]
    internal static partial int fx_id_table_remove(Table* table, ulong handle);
    [LibraryImport(Library, EntryPoint = "fx_id_table_clear")]
    [UnmanagedCallConv(CallConvs = [typeof(CallConvCdecl)])]
    internal static partial int fx_id_table_clear(Table* table);
    [LibraryImport(Library, EntryPoint = "fx_id_table_next")]
    [UnmanagedCallConv(CallConvs = [typeof(CallConvCdecl)])]
    internal static partial int fx_id_table_next(Table* table, nuint* cursor, ulong* handle);
}
