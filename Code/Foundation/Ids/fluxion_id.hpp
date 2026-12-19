// SPDX-License-Identifier: MIT OR Apache-2.0
#ifndef FLUXION_ID_HPP
#define FLUXION_ID_HPP
#include "fluxion_id.h"
#include <array>
#include <algorithm>
#include <compare>
#include <exception>
#include <functional>
#include <limits>
#include <optional>
#include <ostream>
#include <span>
#include <stdexcept>
#include <string>
#include <string_view>
#include <type_traits>
#include <utility>
#include <vector>
namespace fluxion::id {
using Bytes = std::span<const uint8_t>;
using Buffer = std::span<uint8_t>;
inline const uint8_t *text(std::string_view s) {
    return reinterpret_cast<const uint8_t *>(s.data());
}
class Error : public std::runtime_error {
  public:
    int status;
    explicit Error(int s) : std::runtime_error(message(s)), status(s) {}
    static const char *message(int s) {
        switch (s) {
        case FX_ID_INVALID_CHARACTER:
            return "invalid character";
        case FX_ID_INVALID_LENGTH:
            return "invalid length";
        case FX_ID_NO_SPACE:
            return "no space left";
        case FX_ID_PREFIX_TOO_LONG:
            return "prefix too long";
        case FX_ID_INVALID_PREFIX:
            return "invalid prefix";
        case FX_ID_INVALID_SUFFIX:
            return "invalid suffix";
        case FX_ID_SUFFIX_OVERFLOW:
            return "suffix overflow";
        case FX_ID_WRONG_PREFIX:
            return "wrong prefix";
        case FX_ID_ENTROPY:
            return "entropy source failed";
        case FX_ID_EXHAUSTED:
            return "UUID clock exhausted";
        case FX_ID_NOT_FOUND:
            return "entry not found";
        default:
            return "invalid argument";
        }
    }
};
inline void check(int s) {
    if (s)
        throw Error(s);
}
namespace detail {
template <class R> struct Random {
    static_assert(std::is_void_v<std::invoke_result_t<R &, Buffer>>,
                  "Entropy callback must fill the buffer or throw");
    R &source;
    std::exception_ptr failure;
    static int fill(void *ctx, uint8_t *out, size_t n) noexcept {
        auto &self = *static_cast<Random *>(ctx);
        try {
            self.source(Buffer(out, n));
            return 0;
        } catch (...) {
            self.failure = std::current_exception();
            return 1;
        }
    }
    void finish(int status) {
        if (failure)
            std::rethrow_exception(failure);
        check(status);
    }
};
inline std::strong_ordering order(int n) {
    return n < 0   ? std::strong_ordering::less
           : n > 0 ? std::strong_ordering::greater
                   : std::strong_ordering::equal;
}
} // namespace detail
enum class Variant { ncs, rfc9562, microsoft, reserved };
class Uuid {
    fx_id_uuid value_{};

  public:
    constexpr Uuid() = default;
    explicit constexpr Uuid(fx_id_uuid value) : value_(value) {}
    explicit Uuid(std::span<const uint8_t, 16> bytes) {
        std::copy(bytes.begin(), bytes.end(), value_.bytes);
    }
    static Uuid parse(std::string_view s) {
        Uuid out;
        check(fx_id_uuid_parse(&out.value_, text(s), s.size()));
        return out;
    }
    static Uuid nil() { return {}; }
    static Uuid max() {
        fx_id_uuid value;
        for (auto &b : value.bytes)
            b = 255;
        return Uuid(value);
    }
    static Uuid dns() { return parse("6ba7b810-9dad-11d1-80b4-00c04fd430c8"); }
    static Uuid url() { return parse("6ba7b811-9dad-11d1-80b4-00c04fd430c8"); }
    static Uuid oid() { return parse("6ba7b812-9dad-11d1-80b4-00c04fd430c8"); }
    static Uuid x500() { return parse("6ba7b814-9dad-11d1-80b4-00c04fd430c8"); }
    template <class R> static Uuid random(R &&source) {
        detail::Random<std::remove_reference_t<R>> rng{source, {}};
        Uuid out;
        rng.finish(fx_id_uuid_random(&out.value_, decltype(rng)::fill, &rng));
        return out;
    }
    template <class R> static Uuid sortable(R &&source, int64_t ms) {
        detail::Random<std::remove_reference_t<R>> rng{source, {}};
        Uuid out;
        rng.finish(fx_id_uuid_sortable(&out.value_, decltype(rng)::fill, &rng, ms));
        return out;
    }
    static Uuid from_name(Uuid ns, Bytes name) {
        Uuid out;
        check(fx_id_uuid_from_name(&out.value_, &ns.value_, name.data(), name.size()));
        return out;
    }
    static Uuid from_name(Uuid ns, std::string_view name) {
        return from_name(ns, Bytes(text(name), name.size()));
    }
    const fx_id_uuid &native() const noexcept { return value_; }
    std::span<const uint8_t, 16> bytes() const noexcept { return value_.bytes; }
    std::string string(bool upper = false, uint32_t style = 0) const {
        std::array<uint8_t, 45> out;
        size_t n;
        check(fx_id_uuid_format(out.data(), out.size(), &value_, upper, style, &n));
        return {reinterpret_cast<const char *>(out.data()), n};
    }
    std::string suffix() const {
        std::array<uint8_t, 26> out;
        check(fx_id_base32_encode(out.data(), out.size(), &value_));
        return {reinterpret_cast<const char *>(out.data()), out.size()};
    }
    static Uuid from_suffix(std::string_view s) {
        Uuid out;
        check(fx_id_base32_decode(&out.value_, text(s), s.size()));
        return out;
    }
    uint32_t version() const { return fx_id_uuid_version(&value_); }
    Variant variant() const { return static_cast<Variant>(fx_id_uuid_variant(&value_)); }
    std::optional<int64_t> timestamp() const {
        int64_t ms;
        int s = fx_id_uuid_timestamp(&value_, &ms);
        if (s == FX_ID_NOT_FOUND)
            return {};
        check(s);
        return ms;
    }
    uint64_t hash() const { return fx_id_uuid_hash(&value_); }
    bool is_nil() const { return *this == nil(); }
    bool is_max() const { return *this == max(); }
    bool operator==(const Uuid &other) const {
        return fx_id_uuid_compare(&value_, &other.value_) == 0;
    }
    std::strong_ordering operator<=>(const Uuid &other) const {
        return detail::order(fx_id_uuid_compare(&value_, &other.value_));
    }
    friend std::ostream &operator<<(std::ostream &out, const Uuid &id) {
        return out << id.string();
    }
};
static_assert(sizeof(Uuid) == 16);
class Clock {
    fx_id_clock value_{};

  public:
    Clock() { fx_id_clock_init(&value_); }
    template <class R> Uuid next(R &&source, int64_t ms) {
        detail::Random<std::remove_reference_t<R>> rng{source, {}};
        fx_id_uuid out;
        rng.finish(fx_id_clock_next(&value_, &out, decltype(rng)::fill, &rng, ms));
        return Uuid(out);
    }
};
class TypeId {
    fx_id_typeid value_{};

  public:
    TypeId() = default;
    TypeId(std::string_view prefix, Uuid uuid) {
        check(fx_id_typeid_init(&value_, text(prefix), prefix.size(), &uuid.native()));
    }
    static TypeId parse(std::string_view s) {
        TypeId out;
        check(fx_id_typeid_parse(&out.value_, text(s), s.size()));
        return out;
    }
    static TypeId parse_kind(std::string_view s, std::string_view prefix) {
        check(fx_id_prefix_check(text(prefix), prefix.size()));
        TypeId out;
        check(fx_id_typeid_parse_kind(&out.value_, text(s), s.size(), text(prefix), prefix.size()));
        return out;
    }
    const fx_id_typeid &native() const noexcept { return value_; }
    std::string_view prefix() const & noexcept {
        return {reinterpret_cast<const char *>(value_.prefix_bytes), value_.prefix_len};
    }
    std::string_view prefix() const && = delete;
    bool has_prefix(std::string_view prefix) const {
        return fx_id_typeid_has_prefix(&value_, text(prefix), prefix.size()) != 0;
    }
    Uuid uuid() const { return Uuid(value_.uuid); }
    std::string suffix() const { return uuid().suffix(); }
    std::optional<int64_t> timestamp() const { return uuid().timestamp(); }
    std::string string() const {
        std::array<uint8_t, 90> out;
        size_t n;
        check(fx_id_typeid_format(out.data(), out.size(), &value_, &n));
        return {reinterpret_cast<const char *>(out.data()), n};
    }
    uint64_t hash() const { return fx_id_typeid_hash(&value_); }
    bool operator==(const TypeId &other) const {
        return fx_id_typeid_compare(&value_, &other.value_) == 0;
    }
    std::strong_ordering operator<=>(const TypeId &other) const {
        return detail::order(fx_id_typeid_compare(&value_, &other.value_));
    }
    friend std::ostream &operator<<(std::ostream &out, const TypeId &id) {
        return out << id.string();
    }
};
static_assert(sizeof(TypeId) == 80);
class Kind {
    std::string prefix_;

  public:
    explicit Kind(std::string prefix) : prefix_(std::move(prefix)) {
        check(fx_id_prefix_check(text(prefix_), prefix_.size()));
    }
    TypeId of(Uuid uuid) const { return TypeId(prefix_, uuid); }
    TypeId parse(std::string_view s) const { return TypeId::parse_kind(s, prefix_); }
    bool matches(const TypeId &id) const { return id.has_prefix(prefix_); }
    template <class R> TypeId sortable(R &&rng, int64_t ms) const {
        return of(Uuid::sortable(std::forward<R>(rng), ms));
    }
};
template <class T> class Handle {
    uint64_t value_{};

  public:
    using Target = T;
    constexpr Handle() = default;
    explicit constexpr Handle(uint64_t value) : value_(value) {}
    Handle(uint32_t index, uint32_t generation) : value_(fx_id_handle_make(index, generation)) {}
    uint64_t integer() const noexcept { return value_; }
    uint32_t index() const { return fx_id_handle_index(value_); }
    uint32_t generation() const { return fx_id_handle_generation(value_); }
    bool is_none() const { return generation() == 0; }
    bool operator==(const Handle &) const = default;
    std::string string() const {
        uint8_t out[22];
        size_t n;
        check(fx_id_handle_format(out, sizeof(out), value_, &n));
        return {reinterpret_cast<const char *>(out), n};
    }
    friend std::ostream &operator<<(std::ostream &out, Handle h) { return out << h.string(); }
};
template <class T> class Table {
    static_assert(std::is_nothrow_move_constructible_v<T> || std::is_copy_constructible_v<T>,
                  "Table growth requires a copyable or nothrow movable value");
    std::vector<fx_id_slot> slots_;
    std::vector<std::optional<T>> values_;
    size_t count_ = 0, live_ = 0;
    uint32_t first_free_ = FX_ID_END;
    fx_id_table view() const {
        fx_id_table t;
        fx_id_table_init(&t, const_cast<fx_id_slot *>(slots_.data()), slots_.size());
        t.count = count_;
        t.live = live_;
        t.first_free = first_free_;
        return t;
    }
    void sync(const fx_id_table &t) {
        count_ = t.count;
        live_ = t.live;
        first_free_ = t.first_free;
    }

  public:
    using Handle = fluxion::id::Handle<T>;
    Table() = default;
    Table(const Table &) = delete;
    Table &operator=(const Table &) = delete;
    Table(Table &&other) noexcept { swap(other); }
    Table &operator=(Table &&other) noexcept {
        Table temp(std::move(other));
        swap(temp);
        return *this;
    }
    void swap(Table &other) noexcept {
        slots_.swap(other.slots_);
        values_.swap(other.values_);
        std::swap(count_, other.count_);
        std::swap(live_, other.live_);
        std::swap(first_free_, other.first_free_);
    }
    template <class... A> Handle emplace(A &&...args) {
        // Construct before vector growth, including when arguments refer to an existing value.
        std::optional<T> pending(std::in_place, std::forward<A>(args)...);
        if (first_free_ == FX_ID_END && count_ == slots_.size()) {
            if (count_ == UINT32_MAX)
                throw std::length_error("handle table full");
            size_t capacity = count_ > UINT32_MAX / 2 ? UINT32_MAX : count_ ? count_ * 2 : 8;
            slots_.resize(capacity); // no metadata state changes until the value is constructed
            try {
                values_.resize(capacity);
            } catch (...) {
                slots_.resize(values_.size());
                throw;
            }
        }
        const size_t index = first_free_ == FX_ID_END ? count_ : first_free_;
        values_[index].emplace(std::move_if_noexcept(*pending));
        auto t = view();
        uint64_t h;
        int status = fx_id_table_add(&t, &h);
        if (status) {
            values_[index].reset();
            check(status);
        }
        sync(t);
        return Handle(h);
    }
    Handle add(T value) { return emplace(std::move_if_noexcept(value)); }
    bool contains(Handle h) const {
        auto t = view();
        return fx_id_table_contains(&t, h.integer()) != 0;
    }
    T *get(Handle h) { return contains(h) ? &*values_[h.index()] : nullptr; }
    const T *get(Handle h) const { return contains(h) ? &*values_[h.index()] : nullptr; }
    bool remove(Handle h) {
        auto t = view();
        int s = fx_id_table_remove(&t, h.integer());
        if (s == FX_ID_NOT_FOUND)
            return false;
        check(s);
        sync(t);
        values_[h.index()].reset();
        return true;
    }
    void clear() {
        auto t = view();
        check(fx_id_table_clear(&t));
        sync(t);
        for (auto &v : values_)
            v.reset();
    }
    size_t count() const noexcept { return live_; }
    size_t slot_count() const noexcept { return count_; }
    // As with pointers returned by get(), mutation during traversal invalidates the traversal.
    template <class F> void for_each(F &&visit) {
        auto t = view();
        size_t cursor = 0;
        uint64_t h;
        int s;
        while ((s = fx_id_table_next(&t, &cursor, &h)) == FX_ID_OK) {
            Handle handle(h);
            visit(handle, *values_[handle.index()]);
        }
        if (s != FX_ID_NOT_FOUND)
            check(s);
    }
};
} // namespace fluxion::id
namespace std {
template <> struct hash<fluxion::id::Uuid> {
    size_t operator()(const fluxion::id::Uuid &v) const { return static_cast<size_t>(v.hash()); }
};
template <> struct hash<fluxion::id::TypeId> {
    size_t operator()(const fluxion::id::TypeId &v) const { return static_cast<size_t>(v.hash()); }
};
template <class T> struct hash<fluxion::id::Handle<T>> {
    size_t operator()(fluxion::id::Handle<T> v) const { return hash<uint64_t>{}(v.integer()); }
};
} // namespace std
#endif
