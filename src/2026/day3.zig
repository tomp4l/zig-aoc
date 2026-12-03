const std = @import("std");
const Allocator = std.mem.Allocator;
const Io = std.Io;

const root = @import("../root.zig");
const Solution = root.Solution;
const testing = @import("../testing.zig");

const Coord = struct { x: usize, y: usize };
const Forest = struct {
    map: std.AutoArrayHashMapUnmanaged(Coord, void),

    const empty: @This() = .{
        .map = .empty,
    };

    fn deinit(self: *@This(), allocator: Allocator) void {
        self.map.deinit(allocator);
    }

    fn put(self: *@This(), allocator: Allocator, coord: Coord) !void {
        try self.map.put(allocator, coord, {});
    }

    fn trees(self: *const @This()) []const Coord {
        return self.map.keys();
    }

    fn contains(self: *const @This(), coord: Coord) bool {
        return self.map.contains(coord);
    }
};

pub fn run(allocator: Allocator, input: *std.Io.Reader, solution: *Solution) !void {
    var forest = try parse(allocator, input);
    defer forest.deinit(allocator);

    const counts = countSquares(&forest);
    try solution.part1(counts.grid_aligned);
    try solution.part2(counts.all);
}

fn parse(allocator: Allocator, input: *std.Io.Reader) !Forest {
    var forest: Forest = .empty;
    errdefer forest.deinit(allocator);

    var coord: Coord = .{ .x = 0, .y = 0 };
    while (input.takeByte()) |c| {
        switch (c) {
            '#' => {
                try forest.put(allocator, coord);
                coord.x += 1;
            },
            '.' => {
                coord.x += 1;
            },
            '\n' => {
                coord.x = 0;
                coord.y += 1;
            },
            else => return error.UnexpectedChar,
        }
    } else |err| switch (err) {
        error.EndOfStream => return forest,
        else => return err,
    }
}

const SquareCount = struct {
    grid_aligned: usize,
    all: usize,
};

fn countSquares(forest: *const Forest) SquareCount {
    var count: SquareCount = .{
        .all = 0,
        .grid_aligned = 0,
    };

    for (forest.trees()) |start| {
        for (forest.trees()) |c| {
            if (c.x > start.x and c.y >= start.y) {
                const dx = c.x - start.x;
                const dy = c.y - start.y;

                if (start.y < dx) continue;

                const a: Coord = .{
                    .x = start.x + dy,
                    .y = start.y - dx,
                };

                const b: Coord = .{
                    .x = c.x + dy,
                    .y = c.y - dx,
                };

                if (forest.contains(a) and forest.contains(b)) {
                    count.all += 1;
                    if (dy == 0) {
                        count.grid_aligned += 1;
                    }
                }
            }
        }
    }

    return count;
}

test "example" {
    const example_input: []const u8 =
        \\#.#.#
        \\.....
        \\#.#.#
        \\.....
        \\#.#.#
    ;

    try testing.assertSolutionOutput(
        run,
        example_input,
        "5",
        "6",
    );
}

test "example 2" {
    const example_input: []const u8 =
        \\#.###
        \\.##.#
        \\##.##
        \\.#.#.
        \\.##.#
    ;

    try testing.assertSolutionOutput(
        run,
        example_input,
        "1",
        "5",
    );
}
