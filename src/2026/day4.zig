const std = @import("std");
const Allocator = std.mem.Allocator;

const parsing = @import("../parsing.zig");
const root = @import("../root.zig");
const Solution = root.Solution;
const testing = @import("../testing.zig");
const Colour = @import("colour.zig").Colour;

const Barcode = struct {
    colours: []const ?Colour,

    fn parse(allocator: Allocator, line: []const u8) !Barcode {
        var colours = try allocator.alloc(?Colour, line.len);
        errdefer allocator.free(colours);

        for (line, 0..) |c, i| {
            switch (c) {
                '?' => colours[i] = null,
                else => colours[i] = try Colour.parse(c),
            }
        }

        return .{ .colours = colours };
    }

    pub fn deinit(self: *@This(), allocator: Allocator) void {
        allocator.free(self.colours);
    }

    fn printCost(self: @This()) usize {
        var seen: std.EnumSet(Colour) = .empty;
        for (self.colours) |maybe_c| {
            if (maybe_c) |c| seen.insert(c);
        }
        const min_size = @max(1, seen.count());
        var size = min_size;
        while (size < self.colours.len) {
            if (self.isValidPeriod(size)) return size;
            size += 1;
        }

        return self.colours.len;
    }

    fn isValidPeriod(self: @This(), size: usize) bool {
        for (0..size) |offset| {
            var expected: ?Colour = null;
            var i = offset;
            while (i < self.colours.len) : (i += size) {
                if (self.colours[i]) |c| {
                    if (expected) |exp| {
                        if (exp != c) return false;
                    } else {
                        expected = c;
                    }
                }
            }
        }
        return true;
    }
};

fn parse(
    allocator: Allocator,
    input: *std.Io.Reader,
) ![]const Barcode {
    return parsing.parseAny(allocator, Barcode.parse, input, '\n');
}

pub fn run(gpa: Allocator, input: *std.Io.Reader, solution: *Solution) !void {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const allocator = arena.allocator();

    const barcodes = try parse(allocator, input);

    var total_cost: usize = 0;
    var total_length: usize = 0;

    for (barcodes) |barcode| {
        const cost = barcode.printCost();
        total_cost += cost;
        total_length += barcode.colours.len;
    }
    try solution.part1(total_cost);

    var colours = try allocator.alloc(?Colour, total_length);
    var start: usize = 0;
    for (barcodes) |barcode| {
        @memcpy(colours[start .. start + barcode.colours.len], barcode.colours);
        start += barcode.colours.len;
    }

    const mega_barcode: Barcode = .{ .colours = colours };
    try solution.part2(mega_barcode.printCost());
}

test "example" {
    const example_input: []const u8 =
        \\rgbrgbrgbr
        \\?rv
        \\o??v???y
        \\??bg?v??
        \\??b?????
        \\???
    ;

    try testing.assertSolutionOutput(
        run,
        example_input,
        "16",
        null,
    );
}

test "example 2" {
    const example_input: []const u8 =
        \\rro??
        \\?g
        \\?g???
        \\??r?????
        \\??g?
        \\??
        \\yy?v?o
        \\???v
        \\b?g??
        \\?y??v?or
        \\????r?o
        \\??
        \\?????
        \\?r??v?r
    ;

    try testing.assertSolutionOutput(
        run,
        example_input,
        "31",
        "16",
    );
}
