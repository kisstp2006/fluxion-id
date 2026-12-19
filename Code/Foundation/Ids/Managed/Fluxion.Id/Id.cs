// SPDX-License-Identifier: MIT OR Apache-2.0
using System.Buffers.Binary;
using System.Diagnostics.CodeAnalysis;
using System.Runtime.CompilerServices;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using TextEncoding = System.Text.Encoding;
namespace Fluxion.Id;

public enum IdStatus { Ok, InvalidArgument, InvalidCharacter, InvalidLength, NoSpace, PrefixTooLong, InvalidPrefix, InvalidSuffix, SuffixOverflow, WrongPrefix, Entropy, Exhausted, NotFound }
public sealed class IdException : ArgumentException
{
    public IdStatus Status { get; }
    public IdException(IdStatus status) : base($"Fluxion ID: {status}") { Status = status; }
}
internal static class Check
{
    internal static void Status(int status) { if (status != 0) throw new IdException((IdStatus)status); }
}
public delegate void RandomFill(Span<byte> bytes);
internal sealed unsafe class RandomBridge : IDisposable
{
    private readonly RandomFill fill;
    private readonly GCHandle handle;
    private Exception? failure;
    internal RandomBridge(RandomFill? source) { fill = source ?? RandomNumberGenerator.Fill; handle = GCHandle.Alloc(this); }
    internal void* Context => (void*)GCHandle.ToIntPtr(handle);
    internal static nint Callback => (nint)(delegate* unmanaged[Cdecl]<void*, byte*, nuint, int>)&Fill;
    [UnmanagedCallersOnly(CallConvs = [typeof(CallConvCdecl)])]
    private static int Fill(void* context, byte* output, nuint count)
    {
        var self = (RandomBridge)GCHandle.FromIntPtr((nint)context).Target!;
        try { self.fill(new Span<byte>(output, checked((int)count))); return 0; }
        catch (Exception e) { self.failure = e; return 1; }
    }
    internal void Finish(int status)
    {
        if (failure is not null) System.Runtime.ExceptionServices.ExceptionDispatchInfo.Capture(failure).Throw();
        Check.Status(status);
    }
    public void Dispose() { handle.Free(); }
}
public enum Variant { Ncs, Rfc9562, Microsoft, Reserved }
[StructLayout(LayoutKind.Sequential)]
public readonly unsafe struct Uuid : IEquatable<Uuid>, IComparable<Uuid>
{
    internal readonly Native.Uuid Value;
    internal Uuid(Native.Uuid value) { Value = value; }
    public Uuid(ReadOnlySpan<byte> bytes)
    {
        if (bytes.Length != 16) throw new ArgumentException("UUID needs 16 bytes", nameof(bytes));
        Value = MemoryMarshal.Read<Native.Uuid>(bytes);
    }
    public static Uuid Nil => default;
    public static Uuid Max => FromUInt128(UInt128.MaxValue);
    public static Uuid Dns => Parse("6ba7b810-9dad-11d1-80b4-00c04fd430c8");
    public static Uuid Url => Parse("6ba7b811-9dad-11d1-80b4-00c04fd430c8");
    public static Uuid Oid => Parse("6ba7b812-9dad-11d1-80b4-00c04fd430c8");
    public static Uuid X500 => Parse("6ba7b814-9dad-11d1-80b4-00c04fd430c8");
    public static Uuid FromUInt128(UInt128 value) { Span<byte> b = stackalloc byte[16]; BinaryPrimitives.WriteUInt128BigEndian(b, value); return new(b); }
    public UInt128 ToUInt128() { Span<byte> b = stackalloc byte[16]; WriteBytes(b); return BinaryPrimitives.ReadUInt128BigEndian(b); }
    public static Uuid FromGuid(Guid guid) { Span<byte> b = stackalloc byte[16]; guid.TryWriteBytes(b, bigEndian: true, out _); return new(b); }
    public Guid ToGuid() { Span<byte> b = stackalloc byte[16]; WriteBytes(b); return new Guid(b, bigEndian: true); }
    public void WriteBytes(Span<byte> destination) { if (destination.Length < 16) throw new ArgumentException("UUID needs 16 bytes", nameof(destination)); var v = Value; MemoryMarshal.Write(destination, in v); }
    public byte[] ToByteArray() { byte[] b = new byte[16]; WriteBytes(b); return b; }
    public static Uuid Parse(string text) { ArgumentNullException.ThrowIfNull(text); return Parse(TextEncoding.UTF8.GetBytes(text)); }
    public static Uuid Parse(ReadOnlySpan<byte> utf8) { Native.Uuid v; fixed (byte* p = utf8) Check.Status(Native.fx_id_uuid_parse(&v, p, (nuint)utf8.Length)); return new(v); }
    public static bool TryParse(string? text, out Uuid value)
    {
        if (text is null) { value = default; return false; }
        try { value = Parse(text); return true; } catch (IdException) { value = default; return false; }
    }
    public static Uuid Random(RandomFill? random = null) { using var rng = new RandomBridge(random); Native.Uuid v; rng.Finish(Native.fx_id_uuid_random(&v, RandomBridge.Callback, rng.Context)); return new(v); }
    public static Uuid Sortable(long unixMilliseconds, RandomFill? random = null) { using var rng = new RandomBridge(random); Native.Uuid v; rng.Finish(Native.fx_id_uuid_sortable(&v, RandomBridge.Callback, rng.Context, unixMilliseconds)); return new(v); }
    public static Uuid FromName(Uuid namespaceId, string name) { ArgumentNullException.ThrowIfNull(name); return FromName(namespaceId, TextEncoding.UTF8.GetBytes(name)); }
    public static Uuid FromName(Uuid namespaceId, ReadOnlySpan<byte> name) { var ns = namespaceId.Value; Native.Uuid v; fixed (byte* p = name) Check.Status(Native.fx_id_uuid_from_name(&v, &ns, p, (nuint)name.Length)); return new(v); }
    public string ToString(bool upper, uint style = 0) { var v = Value; Span<byte> b = stackalloc byte[45]; nuint n; fixed (byte* p = b) Check.Status(Native.fx_id_uuid_format(p, 45, &v, upper ? 1u : 0u, style, &n)); return TextEncoding.ASCII.GetString(b[..(int)n]); }
    public override string ToString() => ToString(false);
    public string ToUrn() => ToString(false, 2);
    public string ToSuffix() { var v = Value; Span<byte> b = stackalloc byte[26]; fixed (byte* p = b) Check.Status(Native.fx_id_base32_encode(p, 26, &v)); return TextEncoding.ASCII.GetString(b); }
    public static Uuid FromSuffix(string text) { ArgumentNullException.ThrowIfNull(text); var b = TextEncoding.UTF8.GetBytes(text); Native.Uuid v; fixed (byte* p = b) Check.Status(Native.fx_id_base32_decode(&v, p, (nuint)b.Length)); return new(v); }
    public uint Version { get { var v = Value; return Native.fx_id_uuid_version(&v); } }
    public Variant Variant { get { var v = Value; return (Variant)Native.fx_id_uuid_variant(&v); } }
    public long? Timestamp { get { var v = Value; long ms; var s = Native.fx_id_uuid_timestamp(&v, &ms); if (s == (int)IdStatus.NotFound) return null; Check.Status(s); return ms; } }
    public bool IsNil => Equals(Nil);
    public bool IsMax => Equals(Max);
    public ulong Hash() { var v = Value; return Native.fx_id_uuid_hash(&v); }
    public int CompareTo(Uuid other) { var a = Value; var b = other.Value; return Native.fx_id_uuid_compare(&a, &b); }
    // Equal bytes are equal UUIDs, and a UUID's bits are random enough to fold: a dictionary keyed on UUIDs needs no call into the library.
    public bool Equals(Uuid other) => Value.A == other.Value.A && Value.B == other.Value.B;
    public override bool Equals(object? obj) => obj is Uuid other && Equals(other);
    public override int GetHashCode() { ulong folded = Value.A ^ Value.B; return (int)(folded ^ (folded >> 32)); }
    public static bool operator ==(Uuid a, Uuid b) => a.Equals(b);
    public static bool operator !=(Uuid a, Uuid b) => !a.Equals(b);
    public static bool operator <(Uuid a, Uuid b) => a.CompareTo(b) < 0;
    public static bool operator >(Uuid a, Uuid b) => a.CompareTo(b) > 0;
}
public sealed unsafe class Clock
{
    private Native.Clock clock;
    public Clock() { fixed (Native.Clock* p = &clock) Native.fx_id_clock_init(p); }
    public Uuid Next(long unixMilliseconds, RandomFill? random = null)
    {
        using var rng = new RandomBridge(random); Native.Uuid v;
        fixed (Native.Clock* p = &clock) rng.Finish(Native.fx_id_clock_next(p, &v, RandomBridge.Callback, rng.Context, unixMilliseconds)); return new(v);
    }
}
[StructLayout(LayoutKind.Sequential)]
public readonly unsafe struct TypeId : IEquatable<TypeId>, IComparable<TypeId>
{
    private readonly Native.TypeId value;
    internal TypeId(Native.TypeId v) { value = v; }
    public TypeId(string prefix, Uuid uuid)
    {
        ArgumentNullException.ThrowIfNull(prefix); byte[] bytes = TextEncoding.UTF8.GetBytes(prefix); Native.TypeId v; var u = uuid.Value;
        fixed (byte* p = bytes) Check.Status(Native.fx_id_typeid_init(&v, p, (nuint)bytes.Length, &u)); value = v;
    }
    public static TypeId Parse(string text) { ArgumentNullException.ThrowIfNull(text); return Parse(TextEncoding.UTF8.GetBytes(text)); }
    public static TypeId Parse(ReadOnlySpan<byte> utf8) { Native.TypeId v; fixed (byte* p = utf8) Check.Status(Native.fx_id_typeid_parse(&v, p, (nuint)utf8.Length)); return new(v); }
    internal static TypeId ParseKind(string text, byte[] prefix) { ArgumentNullException.ThrowIfNull(text); var bytes = TextEncoding.UTF8.GetBytes(text); Native.TypeId v; fixed (byte* p = bytes, k = prefix) Check.Status(Native.fx_id_typeid_parse_kind(&v, p, (nuint)bytes.Length, k, (nuint)prefix.Length)); return new(v); }
    public static bool TryParse(string? text, out TypeId value)
    {
        if (text is null) { value = default; return false; }
        try { value = Parse(text); return true; } catch (IdException) { value = default; return false; }
    }
    public string Prefix { get { var v = value; return TextEncoding.ASCII.GetString(new ReadOnlySpan<byte>(v.Prefix, v.Length)); } }
    public Uuid Uuid => new(value.Uuid);
    public string Suffix => Uuid.ToSuffix();
    public long? Timestamp => Uuid.Timestamp;
    public bool HasPrefix(string prefix) { ArgumentNullException.ThrowIfNull(prefix); var bytes = TextEncoding.UTF8.GetBytes(prefix); var v = value; fixed (byte* p = bytes) return Native.fx_id_typeid_has_prefix(&v, p, (nuint)bytes.Length) != 0; }
    public override string ToString() { var v = value; Span<byte> b = stackalloc byte[90]; nuint n; fixed (byte* p = b) Check.Status(Native.fx_id_typeid_format(p, 90, &v, &n)); return TextEncoding.ASCII.GetString(b[..(int)n]); }
    public ulong Hash() { var v = value; return Native.fx_id_typeid_hash(&v); }
    public int CompareTo(TypeId other) { var a = value; var b = other.value; return Native.fx_id_typeid_compare(&a, &b); }
    public bool Equals(TypeId other) => CompareTo(other) == 0;
    public override bool Equals(object? obj) => obj is TypeId other && Equals(other);
    public override int GetHashCode() { ulong h = Hash(); return (int)(h ^ (h >> 32)); }
    public static bool operator ==(TypeId a, TypeId b) => a.Equals(b);
    public static bool operator !=(TypeId a, TypeId b) => !a.Equals(b);
    public static bool operator <(TypeId a, TypeId b) => a.CompareTo(b) < 0;
    public static bool operator >(TypeId a, TypeId b) => a.CompareTo(b) > 0;
}
public sealed class Kind
{
    private readonly byte[] prefixBytes;
    public string Prefix { get; }
    public unsafe Kind(string prefix) { ArgumentNullException.ThrowIfNull(prefix); prefixBytes = TextEncoding.UTF8.GetBytes(prefix); fixed (byte* p = prefixBytes) Check.Status(Native.fx_id_prefix_check(p, (nuint)prefixBytes.Length)); Prefix = prefix; }
    public TypeId Of(Uuid uuid) => new(Prefix, uuid);
    public TypeId Sortable(long unixMilliseconds, RandomFill? random = null) => Of(Uuid.Sortable(unixMilliseconds, random));
    public TypeId Parse(string text) => TypeId.ParseKind(text, prefixBytes);
    public bool Matches(TypeId id) => id.HasPrefix(Prefix);
}
public readonly struct Handle<T> : IEquatable<Handle<T>>
{
    public ulong Value { get; }
    public Handle(ulong value) { Value = value; }
    public Handle(uint index, uint generation) { Value = Native.fx_id_handle_make(index, generation); }
    public static Handle<T> None => default;
    public uint Index => Native.fx_id_handle_index(Value);
    public uint Generation => Native.fx_id_handle_generation(Value);
    public bool IsNone => Generation == 0;
    public override unsafe string ToString() { Span<byte> b = stackalloc byte[22]; nuint n; fixed (byte* p = b) Check.Status(Native.fx_id_handle_format(p, 22, Value, &n)); return TextEncoding.ASCII.GetString(b[..(int)n]); }
    public bool Equals(Handle<T> other) => Value == other.Value;
    public override bool Equals(object? obj) => obj is Handle<T> other && Equals(other);
    public override int GetHashCode() => Value.GetHashCode();
    public static bool operator ==(Handle<T> a, Handle<T> b) => a.Equals(b);
    public static bool operator !=(Handle<T> a, Handle<T> b) => !a.Equals(b);
}
public sealed class Table<T> : IEnumerable<(Handle<T> Handle, T Value)>
{
    private Native.Slot[] slots = [];
    private T[] values = [];
    private nuint count, live;
    private uint firstFree = uint.MaxValue;
    private int version;
    private unsafe Native.Table View(Native.Slot* storage) { Native.Table t; Native.fx_id_table_init(&t, storage, (nuint)slots.Length); t.Count = count; t.Live = live; t.FirstFree = firstFree; return t; }
    private void Sync(Native.Table t) { count = t.Count; live = t.Live; firstFree = t.FirstFree; }
    public int Count => (int)live;
    public int SlotCount => (int)count;
    public unsafe Handle<T> Add(T value)
    {
        if (firstFree == uint.MaxValue && count == (nuint)slots.Length)
        {
            int capacity = slots.Length == 0 ? 8 : checked(slots.Length * 2);
            var newSlots = new Native.Slot[capacity]; var newValues = new T[capacity];
            slots.CopyTo(newSlots, 0); values.CopyTo(newValues, 0); slots = newSlots; values = newValues;
        }
        ulong h; fixed (Native.Slot* p = slots) { var t = View(p); Check.Status(Native.fx_id_table_add(&t, &h)); Sync(t); }
        var handle = new Handle<T>(h); values[handle.Index] = value; version++; return handle;
    }
    public unsafe bool Contains(Handle<T> handle) { fixed (Native.Slot* p = slots) { var t = View(p); return Native.fx_id_table_contains(&t, handle.Value) != 0; } }
    public ref T Get(Handle<T> handle) { if (!Contains(handle)) throw new KeyNotFoundException("stale handle"); return ref values[handle.Index]; }
    public bool TryGet(Handle<T> handle, [MaybeNullWhen(false)] out T value) { if (!Contains(handle)) { value = default; return false; } value = values[handle.Index]; return true; }
    public unsafe bool Remove(Handle<T> handle)
    {
        fixed (Native.Slot* p = slots) { var t = View(p); var s = Native.fx_id_table_remove(&t, handle.Value); if (s == (int)IdStatus.NotFound) return false; Check.Status(s); Sync(t); }
        values[handle.Index] = default!; version++; return true;
    }
    public bool TryRemove(Handle<T> handle, [MaybeNullWhen(false)] out T value) { if (!TryGet(handle, out value)) return false; return Remove(handle); }
    public unsafe void Clear() { fixed (Native.Slot* p = slots) { var t = View(p); Check.Status(Native.fx_id_table_clear(&t)); Sync(t); } Array.Clear(values); version++; }
    private unsafe ulong Next(ref nuint cursor) { ulong handle; fixed (Native.Slot* p = slots) fixed (nuint* c = &cursor) { var t = View(p); var s = Native.fx_id_table_next(&t, c, &handle); if (s == (int)IdStatus.NotFound) return 0; Check.Status(s); return handle; } }
    public IEnumerator<(Handle<T> Handle, T Value)> GetEnumerator()
    {
        int expected = version; nuint cursor = 0;
        while (true)
        {
            if (expected != version) throw new InvalidOperationException("table changed during enumeration");
            ulong h = Next(ref cursor); if (h == 0) yield break;
            var handle = new Handle<T>(h); yield return (handle, values[handle.Index]);
        }
    }
    System.Collections.IEnumerator System.Collections.IEnumerable.GetEnumerator() => GetEnumerator();
}
