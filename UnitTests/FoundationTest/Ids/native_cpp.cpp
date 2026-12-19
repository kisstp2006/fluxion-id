// SPDX-License-Identifier: MIT OR Apache-2.0
#include "fluxion_test.h"
#include "fluxion_id.hpp"
#include <cstdlib>
#include <iostream>
#include <memory>
#include <unordered_map>
using namespace fluxion::id;
template <class F> void rejects(int status, F &&f) {
    try {
        f();
        FX_REQUIRE(false);
    } catch (const Error &e) {
        FX_REQUIRE(e.status == status);
    }
}
struct Tracked {
    static inline int live = 0;
    std::string text;
    explicit Tracked(std::string s) : text(std::move(s)) { ++live; }
    Tracked(Tracked &&other) noexcept : text(std::move(other.text)) { ++live; }
    ~Tracked() { --live; }
};
struct Fragile {
    static inline bool fail = false;
    int value;
    explicit Fragile(int n) : value(n) {}
    Fragile(const Fragile &other) : value(other.value) {
        if (fail)
            throw std::runtime_error("copy failed");
    }
};
int main() {
    auto named = Uuid::from_name(Uuid::dns(), "www.example.com");
    FX_REQUIRE(named.string() == "2ed6657d-e927-568b-95e1-2665a8aea6a2");
    FX_REQUIRE(Uuid::parse(named.string(true)) == named);
    FX_REQUIRE(Uuid::parse(named.string(false, 1)) == named);
    FX_REQUIRE(Uuid::parse(named.string(false, 2)) == named);
    FX_REQUIRE(Uuid::from_suffix(named.suffix()) == named);
    FX_REQUIRE(named.version() == 5 && !named.timestamp());
    FX_REQUIRE(Uuid::nil().is_nil() && Uuid::max().is_max());
    uint8_t next = 0;
    auto entropy = [&](Buffer bytes) {
        for (auto &b : bytes)
            b = next++;
    };
    auto random = Uuid::random(entropy);
    FX_REQUIRE(random.bytes()[6] == 0x46 && random.bytes()[8] == 0x88);
    auto sorted = Uuid::sortable(entropy, 1700000000000);
    FX_REQUIRE(sorted.timestamp() == 1700000000000);
    Clock clock;
    auto previous = clock.next(entropy, -10);
    for (size_t i = 0; i < 12000; ++i) {
        auto id = clock.next(entropy, -9);
        FX_REQUIRE(id > previous);
        previous = id;
    }
    try {
        clock.next([](Buffer) { throw std::runtime_error("rng failed"); }, 100000);
        FX_REQUIRE(false);
    } catch (const std::runtime_error &e) {
        FX_REQUIRE(std::string(e.what()) == "rng failed");
    }
    FX_REQUIRE(clock.next(entropy, 0) > previous);
    Kind asset("asset");
    auto typed = asset.of(named);
    FX_REQUIRE(asset.matches(typed) && asset.parse(typed.string()) == typed);
    FX_REQUIRE(typed.prefix() == "asset" && typed.uuid() == named && typed.suffix() == named.suffix());
    rejects(FX_ID_WRONG_PREFIX, [&] { Kind("user").parse(typed.string()); });
    rejects(FX_ID_INVALID_PREFIX, [] { Kind("a_"); });
    rejects(FX_ID_SUFFIX_OVERFLOW, [] { TypeId::parse("asset_80000000000000000000000000"); });
    std::unordered_map<Uuid, int> lookup;
    lookup[named] = 42;
    FX_REQUIRE(lookup[Uuid::parse(named.string())] == 42);
    std::unordered_map<TypeId, int> typed_lookup;
    typed_lookup[typed] = 9;
    FX_REQUIRE(typed_lookup[TypeId::parse(typed.string())] == 9);
    static_assert(!std::is_convertible_v<Handle<int>, Handle<float>>);
    static_assert(sizeof(Handle<int>) == 8);
    FX_REQUIRE(Handle<int>().string() == "#none");
    {
        Table<Tracked> table;
        auto a = table.emplace("alpha");
        auto b = table.emplace("beta");
        FX_REQUIRE(table.count() == 2 && Tracked::live == 2);
        for (int i = 0; i < 1000; ++i)
            table.emplace("entry");
        FX_REQUIRE(table.get(a)->text == "alpha");
        FX_REQUIRE(table.remove(a) && !table.get(a));
        auto reused = table.emplace("reuse");
        FX_REQUIRE(reused.index() == a.index() && reused.generation() != a.generation());
        size_t visited = 0;
        table.for_each([&](auto h, auto &v) {
            FX_REQUIRE(table.get(h) == &v);
            ++visited;
        });
        FX_REQUIRE(visited == table.count());
        Table<Tracked> moved(std::move(table));
        FX_REQUIRE(moved.contains(b) && table.count() == 0);
        table.emplace("fresh");
        moved.clear();
        FX_REQUIRE(!moved.contains(reused));
        FX_REQUIRE(Tracked::live == 1);
        auto after = moved.emplace("after");
        FX_REQUIRE(after.index() == 0 && !moved.contains(a));
    }
    FX_REQUIRE(Tracked::live == 0);
    {
        Table<Fragile> table;
        auto h = table.emplace(7);
        Fragile::fail = true;
        try {
            table.emplace(8);
            FX_REQUIRE(false);
        } catch (const std::runtime_error &) {
        }
        FX_REQUIRE(table.count() == 1 && table.get(h)->value == 7);
        Fragile::fail = false;
        FX_REQUIRE(table.emplace(9).index() == 1);
        for (int i = 0; i < 6; ++i)
            table.emplace(i);
        Fragile::fail = true;
        try {
            table.emplace(99);
            FX_REQUIRE(false);
        } catch (const std::runtime_error &) {
        }
        FX_REQUIRE(table.count() == 8 && table.get(h)->value == 7);
        Fragile::fail = false;
        FX_REQUIRE(table.emplace(10).index() == 8);
    }
    Table<std::unique_ptr<int>> pointers;
    auto p = pointers.emplace(std::make_unique<int>(77));
    FX_REQUIRE(**pointers.get(p) == 77);
    pointers.clear();
    FX_REQUIRE(!pointers.get(p));
return fx_test_result("C++ ID: common C core, exceptions, typed handles and value lifetimes");
}
