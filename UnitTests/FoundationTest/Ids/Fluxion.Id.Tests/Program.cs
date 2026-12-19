// SPDX-License-Identifier: MIT OR Apache-2.0
using Fluxion.Id;
using System.Buffers.Binary;
using System.Runtime.CompilerServices;
using System.Runtime.InteropServices;
using System.Text;
static class Program
{
    static int assertions;
    static void Require(bool condition) { assertions++; if (!condition) throw new Exception($"ID assertion {assertions} failed"); }
    static void Reject(IdStatus expected, Action action) { try { action(); throw new Exception("error was expected"); } catch (IdException e) { Require(e.Status == expected); } }
    static void Golden()
    {
        using var stream = typeof(Program).Assembly.GetManifestResourceStream("legacy_ids.bin")!;
        using var buffer = new MemoryStream(); stream.CopyTo(buffer); byte[] data = buffer.ToArray();
        Require(data.AsSpan(0, 4).SequenceEqual("FXID"u8));
        byte[] name = new byte[1024]; for (int j = 0; j < name.Length; j++) name[j] = (byte)(j * 13 + 7);
        for (int i = 0; i < 1025; i++)
        {
            ReadOnlySpan<byte> row = data.AsSpan(8 + i * 138, 138); var uuid = new Uuid(row[..16]);
            Require(Uuid.FromName(uuid, name.AsSpan(0, i)).ToByteArray().AsSpan().SequenceEqual(row.Slice(16, 16)));
            Require(uuid.Hash() == BinaryPrimitives.ReadUInt64LittleEndian(row[32..40]));
            char[] prefix = new char[i % 64]; for (int j = 0; j < prefix.Length; j++) prefix[j] = j != 0 && j + 1 < prefix.Length && j % 3 == 1 ? '_' : (char)('a' + (i + j) % 26);
            var typed = new TypeId(new string(prefix), uuid); Require(typed.Hash() == BinaryPrimitives.ReadUInt64LittleEndian(row[40..48]));
            Require(typed.Suffix == Encoding.ASCII.GetString(row[112..138]));
            Require(TypeId.Parse(typed.ToString()) == typed); Require(Uuid.FromGuid(uuid.ToGuid()) == uuid);
        }
    }
    [MethodImpl(MethodImplOptions.NoInlining)]
    static WeakReference AddAndRemove(Table<object> table) { var value = new object(); var weak = new WeakReference(value); var h = table.Add(value); Require(table.Remove(h)); return weak; }
    static void Handles()
    {
        Require(Marshal.SizeOf<Uuid>() == 16 && Marshal.SizeOf<TypeId>() == 80);
        var table = new Table<string>(); var a = table.Add("alpha"); var b = table.Add("beta");
        for (int i = 0; i < 1000; i++) table.Add("entry"); Require(table.Get(a) == "alpha");
        table.Get(a) = "changed"; Require(table.TryGet(a, out var value) && value == "changed");
        Require(table.TryRemove(a, out value) && value == "changed" && !table.Contains(a)); var reused = table.Add("reused");
        Require(reused.Index == a.Index && reused.Generation != a.Generation); Require(!table.Remove(a));
        int visited = 0; foreach (var entry in table) { Require(table.Get(entry.Handle) == entry.Value); visited++; }
        Require(visited == table.Count);
        var iterator = table.GetEnumerator(); Require(iterator.MoveNext()); table.Remove(b);
        try { iterator.MoveNext(); throw new Exception("enumeration must fail"); } catch (InvalidOperationException) { }
        table.Clear(); Require(!table.Contains(reused) && table.Count == 0 && table.SlotCount == 1002);
        var after = table.Add("after"); Require(after.Index == 0 && !table.Contains(a));
        Require(Handle<int>.None.ToString() == "#none" && Handle<int>.None.IsNone);
        var max = new Handle<int>(uint.MaxValue, uint.MaxValue); Require(max.Value == ulong.MaxValue && max.ToString() == "#4294967295v4294967295");
        var references = new Table<object>(); var weak = AddAndRemove(references);
        GC.Collect(); GC.WaitForPendingFinalizers(); GC.Collect(); Require(!weak.IsAlive); GC.KeepAlive(references);
        var random = new Random(17); var model = new Dictionary<Handle<int>, int>(); var ints = new Table<int>();
        for (int i = 0; i < 10000; i++)
        {
            if (model.Count != 0 && random.Next(2) == 0) { var entry = model.First(); Require(ints.TryRemove(entry.Key, out int v) && v == entry.Value); model.Remove(entry.Key); Require(!ints.Contains(entry.Key)); }
            else { var h = ints.Add(i); model.Add(h, i); }
            Require(ints.Count == model.Count);
        }
        foreach (var (h, v) in ints) Require(model[h] == v);
    }
    public static void Main()
    {
        Golden(); var named = Uuid.FromName(Uuid.Dns, "www.example.com"); Require(named.ToString() == "2ed6657d-e927-568b-95e1-2665a8aea6a2");
        Require(Uuid.Parse(named.ToString(true)) == named && Uuid.Parse(named.ToUrn()) == named);
        Require(Uuid.FromUInt128(named.ToUInt128()) == named && Uuid.FromSuffix(named.ToSuffix()) == named);
        Require(Uuid.Nil.IsNil && Uuid.Max.IsMax && named.Version == 5 && named.Variant == Variant.Rfc9562 && named.Timestamp is null);
        Require(!Uuid.TryParse(null, out _) && !Uuid.TryParse("oops", out _) && !TypeId.TryParse("wrong", out _));
        Reject(IdStatus.InvalidCharacter, () => Uuid.Parse("g0000000000000000000000000000000"));
        Reject(IdStatus.InvalidLength, () => Uuid.Parse("0"));
        byte next = 0; RandomFill entropy = bytes => { for (int i = 0; i < bytes.Length; i++) bytes[i] = next++; };
        var v4 = Uuid.Random(entropy); Require(v4.ToByteArray()[6] == 0x46 && v4.ToByteArray()[8] == 0x88);
        Require(Uuid.Random().Version == 4); Require(Uuid.Sortable(1700000000000, entropy).Timestamp == 1700000000000);
        Require(Uuid.Sortable(long.MaxValue, entropy).Timestamp == 0xFFFFFFFFFFFF);
        var clock = new Clock(); var previous = clock.Next(-100, entropy);
        for (int i = 0; i < 12000; i++) { var id = clock.Next(-99, entropy); Require(id > previous); previous = id; }
        try { clock.Next(100000, _ => throw new IOException("entropy failed")); throw new Exception("exception expected"); } catch (IOException) { }
        Require(clock.Next(0, entropy) > previous);
        var kind = new Kind("asset"); var typed = kind.Of(named); Require(kind.Matches(typed) && kind.Parse(typed.ToString()) == typed && typed.Prefix == "asset");
        Reject(IdStatus.WrongPrefix, () => new Kind("user").Parse(typed.ToString()));
        Reject(IdStatus.InvalidPrefix, () => new Kind("a_")); Reject(IdStatus.PrefixTooLong, () => new Kind(new string('a', 64)));
        Reject(IdStatus.SuffixOverflow, () => TypeId.Parse("asset_80000000000000000000000000"));
        Reject(IdStatus.InvalidSuffix, () => TypeId.Parse("asset_0000000000000000000000000I"));
        Require(default(TypeId).ToString() == "00000000000000000000000000");
        Require(new Dictionary<Uuid, int> { [named] = 7 }[Uuid.Parse(named.ToString())] == 7);
        Handles(); Console.WriteLine($"C# ID: {assertions} assertions passed");
    }
}
