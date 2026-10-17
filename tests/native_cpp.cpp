// SPDX-License-Identifier: CC0-1.0
#include "fluxion_id.hpp"
#include <cstdlib>
#include <iostream>
#include <memory>
#include <unordered_map>
#define REQUIRE(x)                                                                                 \
    do {                                                                                           \
        if (!(x)) {                                                                                \
            std::cerr << "line " << __LINE__ << ": " << #x << '\n';                                \
            std::exit(1);                                                                          \
        }                                                                                          \
    } while (0)
using namespace fluxion::id;
template <class F> void rejects(int status, F &&f) {
    try {
        f();
        REQUIRE(false);
    } catch (const Error &e) {
        REQUIRE(e.status == status);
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
    REQUIRE(named.string() == "2ed6657d-e927-568b-95e1-2665a8aea6a2");
    REQUIRE(Uuid::parse(named.string(true)) == named);
    REQUIRE(Uuid::parse(named.string(false, 1)) == named);
    REQUIRE(Uuid::parse(named.string(false, 2)) == named);
    REQUIRE(Uuid::from_suffix(named.suffix()) == named);
    REQUIRE(named.version() == 5 && !named.timestamp());
    REQUIRE(Uuid::nil().is_nil() && Uuid::max().is_max());
    uint8_t next = 0;
    auto entropy = [&](Buffer bytes) {
        for (auto &b : bytes)
            b = next++;
    };
    auto random = Uuid::random(entropy);
    REQUIRE(random.bytes()[6] == 0x46 && random.bytes()[8] == 0x88);
    auto sorted = Uuid::sortable(entropy, 1700000000000);
    REQUIRE(sorted.timestamp() == 1700000000000);
    Clock clock;
    auto previous = clock.next(entropy, -10);
    for (size_t i = 0; i < 12000; ++i) {
        auto id = clock.next(entropy, -9);
        REQUIRE(id > previous);
        previous = id;
    }
    try {
        clock.next([](Buffer) { throw std::runtime_error("rng failed"); }, 100000);
        REQUIRE(false);
    } catch (const std::runtime_error &e) {
        REQUIRE(std::string(e.what()) == "rng failed");
    }
    REQUIRE(clock.next(entropy, 0) > previous);
    Kind asset("asset");
    auto typed = asset.of(named);
    REQUIRE(asset.matches(typed) && asset.parse(typed.string()) == typed);
    REQUIRE(typed.prefix() == "asset" && typed.uuid() == named && typed.suffix() == named.suffix());
    rejects(FXI_WRONG_PREFIX, [&] { Kind("user").parse(typed.string()); });
    rejects(FXI_INVALID_PREFIX, [] { Kind("a_"); });
    rejects(FXI_SUFFIX_OVERFLOW, [] { TypeId::parse("asset_80000000000000000000000000"); });
    std::unordered_map<Uuid, int> lookup;
    lookup[named] = 42;
    REQUIRE(lookup[Uuid::parse(named.string())] == 42);
    std::unordered_map<TypeId, int> typed_lookup;
    typed_lookup[typed] = 9;
    REQUIRE(typed_lookup[TypeId::parse(typed.string())] == 9);
    static_assert(!std::is_convertible_v<Handle<int>, Handle<float>>);
    static_assert(sizeof(Handle<int>) == 8);
    REQUIRE(Handle<int>().string() == "#none");
    {
        Table<Tracked> table;
        auto a = table.emplace("alpha");
        auto b = table.emplace("beta");
        REQUIRE(table.count() == 2 && Tracked::live == 2);
        for (int i = 0; i < 1000; ++i)
            table.emplace("entry");
        REQUIRE(table.get(a)->text == "alpha");
        REQUIRE(table.remove(a) && !table.get(a));
        auto reused = table.emplace("reuse");
        REQUIRE(reused.index() == a.index() && reused.generation() != a.generation());
        size_t visited = 0;
        table.for_each([&](auto h, auto &v) {
            REQUIRE(table.get(h) == &v);
            ++visited;
        });
        REQUIRE(visited == table.count());
        Table<Tracked> moved(std::move(table));
        REQUIRE(moved.contains(b) && table.count() == 0);
        table.emplace("fresh");
        moved.clear();
        REQUIRE(!moved.contains(reused));
        REQUIRE(Tracked::live == 1);
        auto after = moved.emplace("after");
        REQUIRE(after.index() == 0 && !moved.contains(a));
    }
    REQUIRE(Tracked::live == 0);
    {
        Table<Fragile> table;
        auto h = table.emplace(7);
        Fragile::fail = true;
        try {
            table.emplace(8);
            REQUIRE(false);
        } catch (const std::runtime_error &) {
        }
        REQUIRE(table.count() == 1 && table.get(h)->value == 7);
        Fragile::fail = false;
        REQUIRE(table.emplace(9).index() == 1);
        for (int i = 0; i < 6; ++i)
            table.emplace(i);
        Fragile::fail = true;
        try {
            table.emplace(99);
            REQUIRE(false);
        } catch (const std::runtime_error &) {
        }
        REQUIRE(table.count() == 8 && table.get(h)->value == 7);
        Fragile::fail = false;
        REQUIRE(table.emplace(10).index() == 8);
    }
    Table<std::unique_ptr<int>> pointers;
    auto p = pointers.emplace(std::make_unique<int>(77));
    REQUIRE(**pointers.get(p) == 77);
    pointers.clear();
    REQUIRE(!pointers.get(p));
    std::cout << "C++ ID: common C core, exceptions, typed handles and value lifetimes passed\n";
}
