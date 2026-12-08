const std = @import("std");
const Allocator = std.mem.Allocator;

const root = @import("../root.zig");
const Solution = root.Solution;
const testing = @import("../testing.zig");

const security_addition = 100000000000000;

// Seed: abcde
// Password start: 60
// Password length: 8
const Input = struct {
    seed: []const u8,
    start: usize,
    length: usize,

    fn parse(allocator: Allocator, input: *std.Io.Reader) !Input {
        const seed_line = try input.takeDelimiterExclusive('\n');
        try input.discardAll(1);
        const start_line = try input.takeDelimiterExclusive('\n');
        try input.discardAll(1);
        const length_line = try input.takeDelimiterExclusive('\n');

        const seed_prefix = "Seed: ";
        const start_prefix = "Password start: ";
        const length_prefix = "Password length: ";

        if (!std.mem.startsWith(u8, seed_line, seed_prefix)) return error.InvalidFormat;
        if (!std.mem.startsWith(u8, start_line, start_prefix)) return error.InvalidFormat;
        if (!std.mem.startsWith(u8, length_line, length_prefix)) return error.InvalidFormat;

        const start = try std.fmt.parseInt(usize, start_line[start_prefix.len..], 10);

        if (start < 1) return error.InvalidStart;

        return .{
            .seed = try allocator.dupe(u8, seed_line[seed_prefix.len..]),
            .start = start,
            .length = try std.fmt.parseInt(usize, length_line[length_prefix.len..], 10),
        };
    }

    fn deinit(self: *@This(), allocator: Allocator) void {
        allocator.free(self.seed);
    }
};

pub fn run(allocator: Allocator, input: *std.Io.Reader, solution: *Solution) !void {
    var inputs: Input = try .parse(allocator, input);
    defer inputs.deinit(allocator);

    const password = try solve(allocator, inputs.seed, inputs.start, inputs.length);
    defer allocator.free(password);
    try solution.part1(password);

    const password_secure = try solve(allocator, inputs.seed, inputs.start + security_addition, inputs.length);
    defer allocator.free(password_secure);
    try solution.part2(password_secure);
}

fn solve(allocator: Allocator, seed: []const u8, start: usize, length: usize) ![]const u8 {
    const password = try allocator.alloc(u8, length);
    errdefer allocator.free(password);

    for (0..length) |p| {
        password[p] = charAt(seed, start + p);
    }

    return password;
}

fn charAt(seed: []const u8, pos: usize) u8 {
    std.debug.assert(pos > 0);
    if (pos <= seed.len) return seed[pos - 1];

    var guess: usize = std.math.sqrt(2 * pos);
    while (seed.len + guess * (guess + 1) / 2 >= pos) guess -= 1;

    const target_step_before = guess;
    const target_step = target_step_before + 1;

    const pre_target: usize = target_step_before * (target_step_before + 1) / 2 + seed.len;
    const post_target: usize = pre_target + target_step;

    const from_end = post_target - pos;

    const offset = target_step + from_end;

    return charAt(seed, offset);
}

test "example" {
    const example_input: []const u8 =
        \\Seed: abcde
        \\Password start: 60
        \\Password length: 8
    ;

    try testing.assertSolutionOutput(
        run,
        example_input,
        "dceacbed",
        "edebcaac",
    );
}

test "char at" {
    const seed = "abcde";
    try std.testing.expectEqual('a', charAt(seed, 1));
    try std.testing.expectEqual('e', charAt(seed, 5));
    try std.testing.expectEqual('a', charAt(seed, 6));
    try std.testing.expectEqual('c', charAt(seed, 7));
    try std.testing.expectEqual('b', charAt(seed, 8));
    try std.testing.expectEqual('d', charAt(seed, 60));
    try std.testing.expectEqual('e', charAt(seed, security_addition + 60));
}
