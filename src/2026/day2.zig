const std = @import("std");
const Allocator = std.mem.Allocator;

const root = @import("../root.zig");
const Solution = root.Solution;
const testing = @import("../testing.zig");

const Colour = enum {
    red,
    orange,
    yellow,
    green,
    blue,
    violet,

    fn parse(c: u8) !@This() {
        return switch (c) {
            'r' => .red,
            'o' => .orange,
            'y' => .yellow,
            'g' => .green,
            'b' => .blue,
            'v' => .violet,
            else => error.InvalidColour,
        };
    }

    const size: usize = @typeInfo(Colour).@"enum".field_names.len;
};

pub fn run(gpa: Allocator, input: *std.Io.Reader, solution: *Solution) !void {
    const colours = try parse(gpa, input);
    defer gpa.free(colours);

    try solution.part1(part1(colours));
    try solution.part2(part2(colours));
}

fn parse(allocator: Allocator, input: *std.Io.Reader) ![]Colour {
    var buffer: [1024]u8 = undefined;
    var colours: std.ArrayList(Colour) = .empty;
    while (true) {
        const bytes = try input.readSliceShort(&buffer);
        if (bytes == 0) break;

        for (0..bytes) |i| {
            try colours.append(allocator, try .parse(buffer[i]));
        }
    }
    return colours.toOwnedSlice(allocator);
}

fn colourAt(index: usize) Colour {
    return @fromBackingInt(@intCast(index % Colour.size));
}

fn part1(colours: []const Colour) usize {
    var position: usize = 0;

    for (colours) |colour| {
        position += 1;
        while (colour != colourAt(position)) {
            position += 1;
        }
    }
    return position;
}

fn part2(colours: []const Colour) usize {
    var all_colours: std.EnumSet(Colour) = .initMany(colours);

    var buffer: [Colour.size]Colour = undefined;
    var order: std.ArrayList(Colour) = .initBuffer(&buffer);
    var best_distance: usize = 0;

    while (true) {
        var iter = all_colours.iterator();
        var best = iter.next() orelse break;
        order.appendAssumeCapacity(best);
        best_distance = part1(order.items);

        while (iter.next()) |c| {
            order.items[order.items.len - 1] = c;
            const distance = part1(order.items);
            if (distance > best_distance) {
                best_distance = distance;
                best = c;
            }
        }

        order.items[order.items.len - 1] = best;
        all_colours.remove(best);
    }

    return best_distance + Colour.size * (colours.len - order.items.len);
}

test "example" {
    const example_input: []const u8 =
        \\roygbv
    ;

    try testing.assertSolutionOutput(
        run,
        example_input,
        "11",
        "31",
    );
}

test "part2" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const allocator = arena.allocator();
    var reader = std.Io.Reader.fixed("vrvbvg");
    try std.testing.expectEqual(33, part2(try parse(allocator, &reader)));
    reader = std.Io.Reader.fixed("groovyyoyo");
    try std.testing.expectEqual(55, part2(try parse(allocator, &reader)));
    reader = std.Io.Reader.fixed("roygbvroygbvroygbv");
    try std.testing.expectEqual(103, part2(try parse(allocator, &reader)));
}

test "colour" {
    try std.testing.expectEqual(Colour.red, colourAt(0));
    try std.testing.expectEqual(Colour.orange, colourAt(1));
    try std.testing.expectEqual(Colour.violet, colourAt(5));
    try std.testing.expectEqual(Colour.red, colourAt(6));
}
