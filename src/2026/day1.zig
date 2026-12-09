const std = @import("std");
const Allocator = std.mem.Allocator;

const parsing = @import("../parsing.zig");
const root = @import("../root.zig");
const Solution = root.Solution;
const testing = @import("../testing.zig");

const CountMap = std.AutoHashMapUnmanaged(u32, usize);
const CountEntry = CountMap.Entry;

pub fn run(gpa: Allocator, input: *std.Io.Reader, solution: *Solution) !void {
    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    const allocator = arena.allocator();
    const ids = try parsing.parseIntLines(u32, allocator, input);

    var counts: CountMap = .empty;

    for (ids) |id| {
        const entry = try counts.getOrPutValue(allocator, id, 0);
        entry.value_ptr.* += 1;
    }

    var counts_iter = counts.iterator();
    var counts_entries: std.ArrayList(CountEntry) = try .initCapacity(allocator, counts.size);
    while (counts_iter.next()) |e| {
        try counts_entries.appendBounded(e);
    }
    std.mem.sort(CountEntry, counts_entries.items, {}, (struct {
        fn sort(_: void, a: CountEntry, b: CountEntry) bool {
            return a.value_ptr.* > b.value_ptr.*;
        }
    }).sort);
    const counts_entries_len = counts_entries.items.len;
    if (counts_entries_len < 3) {
        return error.TooFewItems;
    }

    const top_3 = counts_entries.items[0..3];
    var top_3_mult: u32 = 1;
    for (top_3) |i| {
        top_3_mult *= i.key_ptr.*;
    }

    const bottom_3 = counts_entries.items[counts_entries_len - 3 ..];

    var bottom_3_mult: u32 = 1;
    for (bottom_3) |i| {
        bottom_3_mult *= i.key_ptr.*;
    }

    try solution.part1(top_3_mult);
    try solution.part2(bottom_3_mult);
}

test "example" {
    const example_input: []const u8 =
        \\57
        \\57
        \\55
        \\57
        \\76
        \\78
        \\57
        \\45
        \\43
        \\78
        \\43
        \\76
        \\43
        \\78
        \\57
        \\45
        \\57
        \\76
        \\43
        \\43
        \\76
    ;

    try testing.assertSolutionOutput(
        run,
        example_input,
        "186276",
        "193050",
    );
}
