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

fn Microwave(display_size: usize) type {
    return struct {
        display_mem: [display_size]u8 = undefined,
        len: u8 = 0,

        const new: @This() = .{
            .display_mem = @splat('0'),
            .len = 1,
        };

        fn display(self: *const @This()) []const u8 {
            return self.display_mem[0..self.len];
        }

        fn press(self: *@This(), button: Button) void {
            switch (button) {
                .number => |n| {
                    if (self.len >= display_size) return;
                    if (self.len == 1 and self.display_mem[0] == '0') {
                        self.display_mem[0] = n;
                    } else {
                        self.display_mem[self.len] = n;
                        self.len += 1;
                    }
                },
                .divide => |n| {
                    const current = self.value();
                    const new_value = current / n;
                    const v = std.fmt.bufPrint(&self.display_mem, "{}", .{new_value}) catch unreachable;
                    self.len = @intCast(v.len);
                },
                .multiply => |n| {
                    const current = self.value();
                    const new_value = current * n;
                    const backup = self.display_mem;
                    const v = std.fmt.bufPrint(&self.display_mem, "{}", .{new_value}) catch {
                        self.display_mem = backup;
                        return;
                    };
                    self.len = @intCast(v.len);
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

                    const v = std.fmt.bufPrint(&self.display_mem, "{o}", .{self.value()}) catch {
                        self.display_mem = backup;
                        return;
                    };
                    self.len = @intCast(v.len);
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

        fn value(self: @This()) usize {
            return std.fmt.parseInt(usize, self.display(), 10) catch unreachable;
        }

        fn set(self: *@This(), new_value: usize) void {
            const v = std.fmt.bufPrint(self.display_mem[0..display_size], "{}", .{new_value}) catch @panic("Value too large");
            self.len = @intCast(v.len);
        }
    };
}

fn part1(allocator: Allocator, buttons: []const Button) !usize {
    var outcomes: std.AutoArrayHashMapUnmanaged(usize, usize) = .empty;

    defer outcomes.deinit(allocator);
    var microwave: Microwave(8) = .{};
    try outcomes.put(allocator, 0, 0);

    var i: usize = 0;
    while (i < outcomes.count()) : (i += 1) {
        const number = outcomes.keys()[i];
        const count = outcomes.values()[i];
        if (count == 3) break;
        for (buttons) |button| {
            microwave.set(number);
            microwave.press(button);
            const value = try outcomes.getOrPut(allocator, microwave.value());
            if (!value.found_existing) {
                value.value_ptr.* = count + 1;
            }
        }
    }

    var total: usize = 0;
    for (outcomes.keys()) |v| {
        total += v;
    }
    return total;
}

fn part2(allocator: Allocator, buttons: []const Button) !usize {
    var outcomes: std.AutoArrayHashMapUnmanaged(usize, Microwave(4)) = .empty;

    defer outcomes.deinit(allocator);
    try outcomes.put(allocator, 0, .new);

    var i: usize = 0;
    while (i < outcomes.count()) : (i += 1) {
        for (buttons) |button| {
            var microwave = outcomes.values()[i];
            microwave.press(button);
            const value = try outcomes.getOrPut(allocator, microwave.value());
            if (!value.found_existing) {
                value.value_ptr.* = microwave;
            }
        }
    }

    var total: usize = 0;
    for (outcomes.keys()) |v| {
        total += v;
    }
    return total;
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
        var microwave: Microwave(8) = .new;
        for (case.buttons) |button| {
            microwave.press(button);
        }
        try std.testing.expectEqual(case.expected, microwave.value());
    }
}
