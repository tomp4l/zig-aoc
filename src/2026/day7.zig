const std = @import("std");
const Allocator = std.mem.Allocator;

const parsing = @import("../parsing.zig");
const root = @import("../root.zig");
const Solution = root.Solution;
const testing = @import("../testing.zig");

fn assertNextToken(tokens: *std.mem.TokenIterator(u8, .scalar), check: []const u8) !void {
    if (!std.mem.eql(u8, tokens.next() orelse return error.InvalidFormat, check))
        return error.InvalidFormat;
}

//X is at 123,456
const AbsoluteLocationInstruction = struct {
    location: []const u8,
    x: isize,
    y: isize,
    fn parse(allocator: Allocator, line: []const u8) !@This() {
        var tokens = std.mem.tokenizeScalar(u8, line, ' ');

        const location = tokens.next() orelse return error.InvalidFormat;

        try assertNextToken(&tokens, "is");
        try assertNextToken(&tokens, "at");

        const coord = tokens.next() orelse return error.InvalidFormat;

        var coord_tokens = std.mem.tokenizeScalar(u8, coord, ',');

        const x_str = coord_tokens.next() orelse return error.InvalidFormat;
        const y_str = coord_tokens.next() orelse return error.InvalidFormat;
        const x = std.fmt.parseInt(isize, x_str, 10) catch return error.InvalidFormat;
        const y = std.fmt.parseInt(isize, y_str, 10) catch return error.InvalidFormat;

        return .{
            .location = try allocator.dupe(u8, location),
            .x = x,
            .y = y,
        };
    }

    fn deinit(self: *@This(), allocator: Allocator) void {
        allocator.free(self.location);
    }
};
//Y is -2,+8 from X
const RelativeLocationInstruction = struct {
    location: []const u8,
    x: isize,
    y: isize,
    from: []const u8,

    fn parse(allocator: Allocator, line: []const u8) !@This() {
        var tokens = std.mem.tokenizeScalar(u8, line, ' ');

        const location = tokens.next() orelse return error.InvalidFormat;

        try assertNextToken(&tokens, "is");

        const coord = tokens.next() orelse return error.InvalidFormat;

        var coord_tokens = std.mem.tokenizeScalar(u8, coord, ',');

        const x_str = coord_tokens.next() orelse return error.InvalidFormat;
        const y_str = coord_tokens.next() orelse return error.InvalidFormat;

        const x_pos = x_str[0] == '+';
        const y_pos = y_str[0] == '+';

        const x_abs = std.fmt.parseInt(isize, x_str[1..], 10) catch return error.InvalidFormat;
        const y_abs = std.fmt.parseInt(isize, y_str[1..], 10) catch return error.InvalidFormat;

        const x = if (x_pos) x_abs else -1 * x_abs;
        const y = if (y_pos) y_abs else -1 * y_abs;

        try assertNextToken(&tokens, "from");
        const from = tokens.next() orelse return error.InvalidFormat;

        return .{
            .location = try allocator.dupe(u8, location),
            .x = x,
            .y = y,
            .from = try allocator.dupe(u8, from),
        };
    }

    fn deinit(self: *@This(), allocator: Allocator) void {
        allocator.free(self.location);
        allocator.free(self.from);
    }
};
//Z is between X and Y
const HalfwayLocationInstruction = struct {
    location: []const u8,
    first: []const u8,
    second: []const u8,

    fn parse(allocator: Allocator, line: []const u8) !@This() {
        var tokens = std.mem.tokenizeScalar(u8, line, ' ');

        const location = tokens.next() orelse return error.InvalidFormat;

        try assertNextToken(&tokens, "is");
        try assertNextToken(&tokens, "between");

        const x = tokens.next() orelse return error.InvalidFormat;

        try assertNextToken(&tokens, "and");

        const y = tokens.next() orelse return error.InvalidFormat;

        return .{
            .location = try allocator.dupe(u8, location),
            .first = try allocator.dupe(u8, x),
            .second = try allocator.dupe(u8, y),
        };
    }

    fn deinit(self: *@This(), allocator: Allocator) void {
        allocator.free(self.location);
        allocator.free(self.first);
        allocator.free(self.second);
    }
};

const LocationInstruction = union(enum) {
    absolute: AbsoluteLocationInstruction,
    relative: RelativeLocationInstruction,
    between: HalfwayLocationInstruction,

    fn parse(allocator: Allocator, line: []const u8) !@This() {
        if (AbsoluteLocationInstruction.parse(allocator, line)) |a| {
            return .{ .absolute = a };
        } else |err| {
            if (err != error.InvalidFormat) return err;
        }
        if (RelativeLocationInstruction.parse(allocator, line)) |a| {
            return .{ .relative = a };
        } else |err| {
            if (err != error.InvalidFormat) return err;
        }
        if (HalfwayLocationInstruction.parse(allocator, line)) |a| {
            return .{ .between = a };
        } else |err| {
            if (err != error.InvalidFormat) return err;
        }
        return error.InvalidFormat;
    }

    pub fn deinit(self: *@This(), allocator: Allocator) void {
        switch (self.*) {
            .absolute => |*a| {
                a.deinit(allocator);
            },
            .relative => |*a| {
                a.deinit(allocator);
            },
            .between => |*a| {
                a.deinit(allocator);
            },
        }
    }
    fn location(self: *const @This()) []const u8 {
        return switch (self.*) {
            .absolute => |a| a.location,
            .relative => |a| a.location,
            .between => |a| a.location,
        };
    }
};

pub fn run(gpa: Allocator, input: *std.Io.Reader, solution: *Solution) !void {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const allocator = arena.allocator();

    const instructions = try parsing.parseAny(allocator, LocationInstruction.parse, input, '\n');

    var locations = try resolveLocations(gpa, instructions);
    defer locations.deinit(gpa);
    const part1_answer = try part1(&locations);

    var solution_buffer: [32]u8 = undefined;
    try solution.part1(try std.fmt.bufPrint(&solution_buffer, "{},{}", .{ part1_answer.x, part1_answer.y }));
    if (part2(&locations)) |part2_answer| {
        try solution.part2(try std.fmt.bufPrint(&solution_buffer, "{},{}", .{ part2_answer.x, part2_answer.y }));
    }
}

const Coord = struct {
    x: isize,
    y: isize,
};

const Matrix = struct {
    column_count: usize,
    row_count: usize = 0,
    data: std.ArrayList(f64) = .empty,

    fn init(row_length: usize) @This() {
        return .{
            .column_count = row_length,
        };
    }

    // zero inits a new row
    fn newRow(self: *@This(), allocator: Allocator) ![]f64 {
        self.row_count += 1;
        const row = try self.data.addManyAsSlice(allocator, self.column_count);
        @memset(row, 0.0);
        return row;
    }

    fn rowAt(self: *@This(), row: usize) []f64 {
        std.debug.assert(row < self.row_count);

        return self.data.items[self.column_count * row .. self.column_count * (row + 1)];
    }

    fn at(self: *const @This(), row: usize, col: usize) f64 {
        std.debug.assert(row < self.row_count);
        std.debug.assert(col < self.column_count);

        return self.data.items[self.column_count * row + col];
    }

    fn set(self: *@This(), row: usize, col: usize, v: f64) void {
        std.debug.assert(row < self.row_count);
        std.debug.assert(col < self.column_count);

        self.data.items[self.column_count * row + col] = v;
    }

    fn swap(self: *@This(), a: usize, b: usize) void {
        std.debug.assert(a < self.row_count);
        std.debug.assert(b < self.row_count);

        for (self.rowAt(a), self.rowAt(b)) |*av, *bv| {
            const tmp = av.*;
            av.* = bv.*;
            bv.* = tmp;
        }
    }

    fn scale(self: *@This(), row: usize, s: f64) void {
        std.debug.assert(row < self.row_count);
        for (0..self.column_count) |i| {
            const v = self.at(row, i);
            self.set(row, i, v * s);
        }
    }

    fn eliminate(self: *@This(), target_row: usize, pivot_row: usize, pivot_col: usize) void {
        const factor = self.at(target_row, pivot_col);
        if (std.math.approxEqAbs(f64, 0.0, factor, 1e-9)) return;
        var target = self.rowAt(target_row);
        const pivot = self.rowAt(pivot_row);

        for (0..self.column_count) |c| {
            const reduction = factor * pivot[c];
            target[c] -= reduction;
        }
    }

    fn deinit(self: *@This(), allocator: Allocator) void {
        self.data.deinit(allocator);
    }

    fn debugPrint(self: *const @This()) void {
        var i: usize = 0;
        while (i < self.data.items.len) : (i += 1) {
            std.debug.print("{d: >7.1} ", .{self.data.items[i]});
            if (i % self.column_count == self.column_count - 1) {
                std.debug.print("\n", .{});
            }
        }
    }
};

fn resolveLocations(allocator: Allocator, instructions: []const LocationInstruction) !std.StringArrayHashMapUnmanaged(Coord) {
    var all_variables: std.StringArrayHashMapUnmanaged(void) = .empty;
    defer all_variables.deinit(allocator);

    for (instructions) |instruction| {
        switch (instruction) {
            .absolute => |a| {
                try all_variables.put(allocator, a.location, {});
            },
            .between => |b| {
                try all_variables.put(allocator, b.location, {});
                try all_variables.put(allocator, b.first, {});
                try all_variables.put(allocator, b.second, {});
            },
            .relative => |r| {
                try all_variables.put(allocator, r.location, {});
                try all_variables.put(allocator, r.from, {});
            },
        }
    }

    var matrix: Matrix = .init(all_variables.count() + 2);
    defer matrix.deinit(allocator);
    const x_index = all_variables.count();
    const y_index = all_variables.count() + 1;

    for (instructions) |instruction| {
        var row = try matrix.newRow(allocator);
        switch (instruction) {
            .absolute => |a| {
                const index = all_variables.getIndex(a.location) orelse unreachable;

                row[index] = 1.0;
                row[x_index] = @floatFromInt(a.x);
                row[y_index] = @floatFromInt(a.y);
            },
            .between => |b| {
                const location_index = all_variables.getIndex(b.location) orelse unreachable;
                const first_index = all_variables.getIndex(b.first) orelse unreachable;
                const second_index = all_variables.getIndex(b.second) orelse unreachable;

                row[location_index] = 2.0;
                row[first_index] = -1.0;
                row[second_index] = -1.0;
            },
            .relative => |r| {
                const location_index = all_variables.getIndex(r.location) orelse unreachable;
                const from_index = all_variables.getIndex(r.from) orelse unreachable;

                row[from_index] = -1.0;
                row[location_index] = 1.0;
                row[x_index] = @floatFromInt(r.x);
                row[y_index] = @floatFromInt(r.y);
            },
        }
    }

    var pivot_row: usize = 0;
    for (0..all_variables.count()) |col| {
        if (pivot_row >= matrix.row_count) break;

        var best_row = pivot_row;
        for (pivot_row + 1..matrix.row_count) |r| {
            if (@abs(matrix.at(r, col)) > @abs(matrix.at(best_row, col))) best_row = r;
        }

        if (std.math.approxEqAbs(f64, 0.0, matrix.at(best_row, col), 1e-9)) continue;

        if (pivot_row != best_row) matrix.swap(pivot_row, best_row);

        const pivot = matrix.at(pivot_row, col);

        matrix.scale(pivot_row, 1.0 / pivot);

        for (0..matrix.row_count) |r| {
            if (r == pivot_row) continue;

            matrix.eliminate(r, pivot_row, col);
        }

        pivot_row += 1;
    }

    var locations: std.StringArrayHashMapUnmanaged(Coord) = .empty;
    errdefer locations.deinit(allocator);

    row_loop: for (0..matrix.row_count) |r| {
        const row = matrix.rowAt(r);
        var solved_index: ?usize = null;

        for (0..all_variables.count()) |i| {
            if (std.math.approxEqAbs(f64, 1.0, row[i], 1e-9)) {
                if (solved_index == null) {
                    solved_index = i;
                } else {
                    continue :row_loop;
                }
            } else if (!std.math.approxEqAbs(f64, 0.0, row[i], 1e-9)) {
                continue :row_loop;
            }
        }

        if (solved_index) |s|
            try locations.put(allocator, all_variables.keys()[s], .{
                .x = @intFromFloat(@round(row[x_index])),
                .y = @intFromFloat(@round(row[y_index])),
            });
    }

    return locations;
}

fn part1(locations: *const std.StringArrayHashMapUnmanaged(Coord)) !Coord {
    return locations.get("SHOVEL") orelse return error.MissingShovel;
}

fn part2(locations: *const std.StringArrayHashMapUnmanaged(Coord)) ?Coord {
    return locations.get("X");
}

test "example" {
    const example_input: []const u8 =
        \\A is at 10606,13707
        \\B is +17,-161 from A
        \\C is -91,+60 from D
        \\E is at 10379,13888
        \\G is +0,-0 from H
        \\SHOVEL is between F and C
        \\F is at 9960,13817
        \\D is between E and B
    ;

    try testing.assertSolutionOutput(
        run,
        example_input,
        "10185,13797",
        null,
    );
}

test "project between" {
    const example_input: []const u8 =
        \\A is at 1,1
        \\B is at 0,0
        \\A is between B and C
        \\SHOVEL is +0,-0 from C
    ;

    try testing.assertSolutionOutput(
        run,
        example_input,
        "2,2",
        null,
    );
}

test "reverse relative" {
    const example_input: []const u8 =
        \\A is at 1,1
        \\A is +1,-1 from B
        \\SHOVEL is +0,-0 from B
    ;

    try testing.assertSolutionOutput(
        run,
        example_input,
        "0,2",
        null,
    );
}

test "chain" {
    const example_input: []const u8 =
        \\A is +1,+1 from B
        \\C is between B and D
        \\C is at 1,1
        \\D is at 0,0
        \\SHOVEL is +0,-0 from A
    ;

    try testing.assertSolutionOutput(
        run,
        example_input,
        "3,3",
        null,
    );
}

test "deduduce equality" {
    const example_inputs: []const []const u8 = &.{
        \\A is between B and C
        \\A is between D and B
        \\C is at 1,1
        \\SHOVEL is +0,-0 from D
        ,
        \\A is between B and C
        \\A is between B and D
        \\C is at 1,1
        \\SHOVEL is +0,-0 from D
        ,
        \\A is between C and B
        \\A is between B and D
        \\C is at 1,1
        \\SHOVEL is +0,-0 from D
        ,
        \\A is between C and B
        \\A is between D and B
        \\C is at 1,1
        \\SHOVEL is +0,-0 from D
        ,
    };

    for (example_inputs) |example_input|
        try testing.assertSolutionOutput(
            run,
            example_input,
            "1,1",
            null,
        );
}

test "deduduce equality more complex" {
    const example_inputs: []const []const u8 = &.{
        \\A is between D and B
        \\C is between B and D
        \\A is at 1,1
        \\SHOVEL is +0,-0 from C
        ,
        \\A is between B and D
        \\C is between B and D
        \\A is at 1,1
        \\SHOVEL is +0,-0 from C
        ,
    };

    for (example_inputs) |example_input|
        try testing.assertSolutionOutput(
            run,
            example_input,
            "1,1",
            null,
        );
}
