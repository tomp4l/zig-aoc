const std = @import("std");
const Allocator = std.mem.Allocator;

const parsing = @import("../parsing.zig");
const root = @import("../root.zig");
const Solution = root.Solution;
const testing = @import("../testing.zig");

const Button = union(enum) {
    number: u8,
    multiply: usize,
    divide: usize,
    transpose: struct { from: u8, to: u8 },
    octal,
    backspace,

    fn parse(input: []const u8) !Button {
        if (input.len < 3) return error.InvalidFormat;
        const trimmed = input[1 .. input.len - 1];
        if (std.mem.eql(u8, "bksp", trimmed)) {
            return .backspace;
        }
        if (std.mem.eql(u8, "oct", trimmed)) {
            return .octal;
        }

        if (trimmed[0] == '*' or trimmed[0] == '/') {
            const number = try std.fmt.parseInt(usize, trimmed[1..], 10);
            if (trimmed[0] == '*') {
                return .{ .multiply = number };
            } else {
                return .{ .divide = number };
            }
        }

        if (trimmed.len == 4 and std.mem.eql(u8, "->", trimmed[1..3])) {
            return .{ .transpose = .{ .from = trimmed[0], .to = trimmed[3] } };
        }

        if (trimmed.len == 1) {
            return .{ .number = trimmed[0] };
        }

        return error.InvalidFormat;
    }
};

const Microwave = struct {
    const DISPLAY_SIZE = 16;
    limit: usize = 16,
    display_mem: [DISPLAY_SIZE]u8 = undefined,
    len: usize = 0,

    fn reset(self: *Microwave) void {
        self.display_mem[0] = '0';
        self.len = 1;
    }

    fn display(self: *const Microwave) []const u8 {
        return self.display_mem[0..self.len];
    }

    fn press(self: *Microwave, button: Button) void {
        const limit = @min(DISPLAY_SIZE, self.limit);
        switch (button) {
            .number => |n| {
                if (self.len >= limit) return;
                self.display_mem[self.len] = n;
                self.len += 1;
            },
            .divide => |n| {
                const current = self.value();
                const new_value = current / n;
                const v = std.fmt.bufPrint(&self.display_mem, "{}", .{new_value}) catch unreachable;
                self.len = v.len;
            },
            .multiply => |n| {
                const current = self.value();
                const new_value = current * n;
                const backup = self.display_mem;
                const v = std.fmt.bufPrint(self.display_mem[0..limit], "{}", .{new_value}) catch {
                    self.display_mem = backup;
                    return;
                };
                self.len = v.len;
            },
            .backspace => {
                if (self.len == 1) {
                    self.display_mem[0] = '0';
                } else {
                    self.len -= 1;
                }
            },
            .octal => {
                const backup = self.display_mem;

                const v = std.fmt.bufPrint(self.display_mem[0..limit], "{o}", .{self.value()}) catch {
                    self.display_mem = backup;
                    return;
                };
                self.len = v.len;
            },
            .transpose => |t| {
                for (self.display_mem[0..self.len]) |*v| {
                    if (v.* == t.from) {
                        v.* = t.to;
                    }
                }
            },
        }
    }

    fn value(self: Microwave) usize {
        return std.fmt.parseInt(usize, self.display(), 10) catch unreachable;
    }

    fn set(self: *Microwave, new_value: usize) void {
        const v = std.fmt.bufPrint(self.display_mem[0..self.limit], "{}", .{new_value}) catch @panic("Value too large");
        self.len = v.len;
    }
};

fn part1(allocator: Allocator, buttons: []const Button) !usize {
    var outcomes: std.AutoArrayHashMapUnmanaged(usize, void) = .empty;

    defer outcomes.deinit(allocator);
    var microwave: Microwave = .{};

    inline for (0..3) |size| {
        var perms: PermutationIterator(size + 1) = .{ .buttons = buttons };

        while (perms.next()) |perm| {
            microwave.reset();
            for (perm) |button| {
                microwave.press(button);
            }
            try outcomes.put(allocator, microwave.value(), {});
        }
    }

    var total: usize = 0;
    for (outcomes.keys()) |v| {
        total += v;
    }
    return total;
}

fn part2(allocator: Allocator, buttons: []const Button) !usize {
    var outcomes: std.AutoArrayHashMapUnmanaged(usize, void) = .empty;

    defer outcomes.deinit(allocator);
    var microwave: Microwave = .{ .limit = 4 };
    try outcomes.put(allocator, 0, {});

    var i: usize = 0;
    while (i < outcomes.count()) : (i += 1) {
        const number = outcomes.keys()[i];
        for (buttons) |button| {
            microwave.set(number);
            microwave.press(button);
            try outcomes.put(allocator, microwave.value(), {});
        }
    }

    var total: usize = 0;
    for (outcomes.keys()) |v| {
        total += v;
    }
    return total;
}

fn PermutationIterator(length: comptime_int) type {
    if (length <= 0) {
        @compileError("Length must be positive");
    }
    if (length == 1) {
        return struct {
            buttons: []const Button,
            index: usize = 0,

            fn next(self: *@This()) ?[]const Button {
                if (self.index >= self.buttons.len) {
                    return null;
                }
                defer self.index += 1;
                return self.buttons[self.index .. self.index + 1];
            }
        };
    }

    return struct {
        buttons: []const Button,
        index: usize = 0,
        inner: ?PermutationIterator(length - 1) = null,
        last: [length]Button = undefined,

        fn next(self: *@This()) ?[]const Button {
            if (self.index >= self.buttons.len) {
                return null;
            }
            if (self.inner == null) {
                self.last[0] = self.buttons[self.index];
                self.inner = .{ .buttons = self.buttons };
            }

            const maybe_next_inner = self.inner.?.next();
            if (maybe_next_inner) |next_inner| {
                @memcpy(self.last[1..], next_inner);
                return &self.last;
            } else {
                self.index += 1;
                self.inner = null;
                return self.next();
            }
        }
    };
}

pub fn run(allocator: Allocator, input: *std.Io.Reader, solution: *Solution) !void {
    const buttons = try parsing.parseAny(allocator, Button.parse, input, ' ');
    defer allocator.free(buttons);

    try solution.part1(try part1(allocator, buttons));
    try solution.part2(try part2(allocator, buttons));
}

test "example" {
    const example_input: []const u8 =
        \\[9] [*9] [/2] [1->9] [oct] [bksp]
    ;

    try testing.assertSolutionOutput(
        run,
        example_input,
        "4268",
        "35332647",
    );
}

test "button presses" {
    const Case = struct {
        expected: usize,
        buttons: []const Button,
    };

    const cases: []const Case = &.{
        .{ .expected = 0, .buttons = &.{} },
        .{ .expected = 1, .buttons = &.{ .{ .number = '9' }, .octal, .backspace } },
        .{ .expected = 2, .buttons = &.{ .{ .number = '9' }, .{ .divide = 2 }, .{ .divide = 2 } } },
        .{ .expected = 89, .buttons = &.{ .{ .number = '9' }, .{ .multiply = 9 }, .{ .transpose = .{ .from = '1', .to = '9' } } } },

        .{ .expected = 999, .buttons = &.{ .{ .number = '9' }, .{ .number = '9' }, .{ .number = '9' } } },
    };

    for (cases) |case| {
        var microwave: Microwave = .{};
        microwave.reset();
        for (case.buttons) |button| {
            microwave.press(button);
        }
        try std.testing.expectEqual(case.expected, microwave.value());
    }
}

test "perms" {
    const buttons: []const Button = &.{ .{ .number = '9' }, .octal, .backspace };

    var perms: PermutationIterator(1) = .{ .buttons = buttons };

    try std.testing.expectEqualSlices(Button, &.{.{ .number = '9' }}, perms.next().?);
    try std.testing.expectEqualSlices(Button, &.{.octal}, perms.next().?);
    try std.testing.expectEqualSlices(Button, &.{.backspace}, perms.next().?);
    try std.testing.expectEqual(null, perms.next());

    var perms2: PermutationIterator(2) = .{ .buttons = buttons };

    try std.testing.expectEqualSlices(Button, &.{ .{ .number = '9' }, .{ .number = '9' } }, perms2.next().?);
    try std.testing.expectEqualSlices(Button, &.{ .{ .number = '9' }, .octal }, perms2.next().?);
    try std.testing.expectEqualSlices(Button, &.{ .{ .number = '9' }, .backspace }, perms2.next().?);
    try std.testing.expectEqualSlices(Button, &.{ .octal, .{ .number = '9' } }, perms2.next().?);
    var count: usize = 0;
    while (perms2.next()) |_| {
        count += 1;
    }
    try std.testing.expectEqual(5, count);
}
