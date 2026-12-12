const std = @import("std");
const Allocator = std.mem.Allocator;

const parsing = @import("../parsing.zig");
const root = @import("../root.zig");
const Solution = root.Solution;
const testing = @import("../testing.zig");

const Number = isize;
const Conditional = enum {
    gt,
    lt,
};

const Operation = enum {
    add,
    sub,
};

const Range = struct {
    min: Number,
    max: Number,

    fn init(bound1: Number, bound2: Number) Range {
        if (bound1 > bound2)
            return .{ .min = bound2, .max = bound1 }
        else
            return .{ .min = bound1, .max = bound2 };
    }

    fn size(self: @This()) usize {
        return @intCast(self.max - self.min + 1);
    }

    fn merge(a: @This(), b: @This()) ?Range {
        if (a.max + 1 < b.min or b.max + 1 < a.min) return null;
        return .{ .min = @min(a.min, b.min), .max = @max(a.max, b.max) };
    }

    fn clampDown(self: @This(), max: Number) ?Range {
        if (max < self.min) return null;
        return .{ .min = self.min, .max = @min(max, self.max) };
    }

    fn clampUp(self: @This(), min: Number) ?Range {
        if (min > self.max) return null;
        return .{ .min = @max(min, self.min), .max = self.max };
    }

    fn lessThan(_: void, a: Range, b: Range) bool {
        return a.min < b.min;
    }
};

const Instruction = struct {
    operation: Operation,
    value: Number,
    condition: ?struct { conditional: Conditional, value: Number },

    fn parse(line: []const u8) !Instruction {
        var tokens = std.mem.tokenizeScalar(u8, line, ' ');

        if (!std.mem.eql(u8, tokens.next() orelse return error.InvalidFormat, "acc")) return error.InvalidFormat;
        if (!std.mem.eql(u8, tokens.next() orelse return error.InvalidFormat, "=")) return error.InvalidFormat;

        const a = tokens.next() orelse return error.InvalidFormat;
        const op = tokens.next() orelse return error.InvalidFormat;
        const b = tokens.next() orelse return error.InvalidFormat;

        const operation: Operation =
            if (std.mem.eql(u8, op, "+"))
                .add
            else if (std.mem.eql(u8, op, "-"))
                .sub
            else
                return error.InvalidFormat;

        if (!std.mem.eql(u8, if (operation == .add) a else b, "acc")) return error.InvalidFormat;

        const value = try std.fmt.parseInt(Number, if (operation == .sub) a else b, 10);

        var self: @This() = .{
            .operation = operation,
            .value = value,
            .condition = null,
        };

        if (tokens.next()) |if_| {
            if (!std.mem.eql(u8, if_, "if")) return error.InvalidFormat;
            if (!std.mem.eql(u8, tokens.next() orelse return error.InvalidFormat, "acc")) return error.InvalidFormat;

            const cond = tokens.next() orelse return error.InvalidFormat;

            const conditional: Conditional =
                if (std.mem.eql(u8, cond, ">"))
                    .gt
                else if (std.mem.eql(u8, cond, "<"))
                    .lt
                else
                    return error.InvalidFormat;

            const conditional_value = try std.fmt.parseInt(Number, tokens.next() orelse return error.InvalidFormat, 10);

            self.condition = .{
                .conditional = conditional,
                .value = conditional_value,
            };
        }

        return self;
    }

    fn apply(self: @This(), number: Number) Number {
        if (self.condition) |c| {
            switch (c.conditional) {
                .gt => if (number <= c.value) return number,
                .lt => if (number >= c.value) return number,
            }
        }
        return switch (self.operation) {
            .add => number + self.value,
            .sub => self.value - number,
        };
    }

    const Ranges = struct {
        ranges: [2]Range = undefined,
        len: usize = 0,
        fn add(self: *@This(), range: Range) void {
            std.debug.assert(self.len < 2);
            self.ranges[self.len] = range;
            self.len += 1;
        }

        fn slice(self: *const @This()) []const Range {
            return self.ranges[0..self.len];
        }

        fn merge(self: *@This()) void {
            if (self.len < 2) return;
            if (self.ranges[0].merge(self.ranges[1])) |merged| {
                self.ranges[0] = merged;
                self.len = 1;
            }
        }

        fn first(self: *const @This()) ?Range {
            if (self.len < 1) return null;
            return self.ranges[0];
        }

        fn second(self: *const @This()) ?Range {
            if (self.len < 2) return null;
            return self.ranges[1];
        }
    };

    fn unapplyRange(self: @This(), range: Range) Ranges {
        const reversed_min = switch (self.operation) {
            .add => range.min - self.value,
            .sub => self.value - range.min,
        };
        const reversed_max = switch (self.operation) {
            .add => range.max - self.value,
            .sub => self.value - range.max,
        };
        const reversed = Range.init(reversed_min, reversed_max);
        var ranges: Ranges = .{};

        if (self.condition) |c| {
            switch (c.conditional) {
                .gt => {
                    if (range.clampDown(c.value)) |v| ranges.add(v);
                    if (reversed.clampUp(c.value + 1)) |v| ranges.add(v);
                },
                .lt => {
                    if (range.clampUp(c.value)) |v| ranges.add(v);
                    if (reversed.clampDown(c.value - 1)) |v| ranges.add(v);
                },
            }
        } else {
            ranges.add(reversed);
        }

        ranges.merge();
        return ranges;
    }
};

pub fn run(allocator: Allocator, input: *std.Io.Reader, solution: *Solution) !void {
    const instructions = try parsing.parseAny(allocator, Instruction.parse, input, '\n');
    defer allocator.free(instructions);

    try solution.part1(compute(instructions, 2026));
    try solution.part2(try count(allocator, instructions, 2026));
}

fn compute(instructions: []const Instruction, start: Number) Number {
    var acc = start;
    for (instructions) |instruction| {
        acc = instruction.apply(acc);
    }
    return acc;
}

fn count(allocator: Allocator, instructions: []const Instruction, search: Number) !usize {
    var results: std.ArrayList(Range) = .empty;
    try results.append(allocator, Range.init(search, search));
    defer results.deinit(allocator);
    var new_results: std.ArrayList(Range) = .empty;
    defer new_results.deinit(allocator);

    for (0..instructions.len) |i| {
        new_results.clearRetainingCapacity();

        const instruction = instructions[instructions.len - i - 1];

        for (results.items) |n| {
            const v = instruction.unapplyRange(n);
            for (v.slice()) |r|
                try new_results.append(allocator, r);
        }
        if (new_results.items.len == 0) return 0;
        results.clearRetainingCapacity();
        var ranges = new_results.items;
        std.mem.sort(Range, ranges, {}, Range.lessThan);
        var last = ranges[0];
        for (ranges[1..]) |next| {
            if (last.merge(next)) |merged| {
                last = merged;
            } else {
                try results.append(allocator, last);
                last = next;
            }
        }
        try results.append(allocator, last);
    }

    var total_size: usize = 0;
    for (results.items) |r| {
        total_size += r.size();
    }
    return total_size;
}

test "example" {
    const example_input: []const u8 =
        \\acc = acc + 48 if acc < 460
        \\acc = 1538 - acc
        \\acc = 2109 - acc if acc > 1055
        \\acc = acc + 513
        \\acc = acc + -8 if acc > 1554
        \\acc = 3937 - acc
        \\acc = 4773 - acc if acc > 2385
        \\acc = acc + 1 if acc > 2380
        \\acc = 4765 - acc if acc < 2382
        \\acc = acc + -1 if acc < 2384
        \\acc = 4769 - acc if acc < 2385
        \\acc = acc + -359
    ;

    try testing.assertSolutionOutput(
        run,
        example_input,
        "3545",
        "40",
    );
}

test "merge" {
    try std.testing.expectEqual(
        Range{ .min = 0, .max = 2 },
        Range.merge(.{ .min = 0, .max = 1 }, .{ .min = 1, .max = 2 }),
    );
    try std.testing.expectEqual(
        Range{ .min = 0, .max = 2 },
        Range.merge(.{ .min = 1, .max = 2 }, .{ .min = 0, .max = 1 }),
    );
    try std.testing.expectEqual(
        Range{ .min = 0, .max = 10 },
        Range.merge(.{ .min = 0, .max = 7 }, .{ .min = 4, .max = 10 }),
    );
    try std.testing.expectEqual(
        Range{ .min = 0, .max = 10 },
        Range.merge(.{ .min = 0, .max = 10 }, .{ .min = 4, .max = 6 }),
    );

    try std.testing.expectEqual(
        Range{ .min = 0, .max = 1 },
        Range.merge(.{ .min = 0, .max = 0 }, .{ .min = 1, .max = 1 }),
    );

    try std.testing.expectEqual(
        Range{ .min = 0, .max = 1 },
        Range.merge(.{ .min = 1, .max = 1 }, .{ .min = 0, .max = 0 }),
    );
}

test "unapply range" {
    const range: Range = .{ .min = 0, .max = 10 };
    var instruction: Instruction = .{ .condition = null, .operation = .add, .value = 1 };
    var expected: Range = .{ .min = -1, .max = 9 };
    try std.testing.expectEqual(expected, instruction.unapplyRange(range).first());
    instruction.operation = .sub;
    expected = .{ .min = -9, .max = 1 };
    try std.testing.expectEqual(expected, instruction.unapplyRange(range).first());

    instruction.operation = .add;
    instruction.condition = .{
        .conditional = .gt,
        .value = 10,
    };
    expected = .{ .min = 0, .max = 10 };
    try std.testing.expectEqual(expected, instruction.unapplyRange(range).first());
    instruction.value = -100;
    try std.testing.expectEqual(expected, instruction.unapplyRange(range).first());
    expected = .{ .min = 100, .max = 110 };
    try std.testing.expectEqual(expected, instruction.unapplyRange(range).second());
    instruction.value = 11;
    instruction.condition = .{
        .conditional = .gt,
        .value = -1,
    };
    try std.testing.expectEqual(null, instruction.unapplyRange(range).first());

    instruction.value = 10;
    instruction.condition = .{
        .conditional = .gt,
        .value = 5,
    };
    expected = .{ .min = 0, .max = 5 };
    try std.testing.expectEqual(expected, instruction.unapplyRange(range).first());
    try std.testing.expectEqual(null, instruction.unapplyRange(range).second());

    instruction.value = -100;
    instruction.condition = .{
        .conditional = .gt,
        .value = 105,
    };
    expected = .{ .min = 0, .max = 10 };

    try std.testing.expectEqual(expected, instruction.unapplyRange(range).first());
    expected = .{ .min = 106, .max = 110 };
    try std.testing.expectEqual(expected, instruction.unapplyRange(range).second());

    instruction = .{
        .operation = .add,
        .value = 10,
        .condition = .{ .conditional = .lt, .value = 5 },
    };
    try std.testing.expectEqual(Range{ .min = 10, .max = 20 }, instruction.unapplyRange(.{ .min = 10, .max = 20 }).first());
    try std.testing.expectEqual(Range{ .min = 0, .max = 4 }, instruction.unapplyRange(.{ .min = 10, .max = 20 }).second());
}
