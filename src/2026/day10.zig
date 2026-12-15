const std = @import("std");
const Allocator = std.mem.Allocator;

const grid = @import("../grid.zig");
const root = @import("../root.zig");
const Solution = root.Solution;
const testing = @import("../testing.zig");

const Tile = enum {
    path,
    crystal,
    robot,
    shelter,

    fn parse(c: u8) ?Tile {
        return switch (c) {
            '.' => .path,
            '#' => .crystal,
            '@' => .robot,
            'S' => .shelter,
            else => null,
        };
    }
};

const Maze = struct {
    tile_grid: grid.Grid(Tile),
    distance_to_shelter: ?[]?usize = null,

    const MAX_ROBOTS = 12;

    fn parse(allocator: Allocator, input: *std.Io.Reader) !@This() {
        var tile_grid: grid.GridBuilder(Tile) = .empty;
        defer tile_grid.deinit(allocator);

        var has_prev = false;

        while (input.takeByte()) |b| {
            if (b == '\n') {
                if (!has_prev) {
                    break;
                } else {
                    has_prev = false;
                    try tile_grid.nextRow();
                    continue;
                }
            }
            has_prev = true;
            try tile_grid.append(allocator, Tile.parse(b) orelse return error.InvalidTile);
        } else |err| {
            if (err != error.EndOfStream) {
                return err;
            }
        }

        return .{
            .tile_grid = try tile_grid.grid(allocator),
        };
    }

    fn moveToShelters(self: *@This(), allocator: Allocator) !usize {
        var distance: usize = 0;

        const dist_to_shelter = try self.distanceToShelters(allocator);
        for (self.tile_grid.values(), 0..) |t, i| {
            if (t == .robot) {
                distance += dist_to_shelter[i] orelse return error.MissingShelter;
            }
        }

        return distance;
    }

    fn distanceToShelters(self: *@This(), allocator: Allocator) ![]const ?usize {
        if (self.distance_to_shelter) |d| {
            return d;
        }
        var distances = try allocator.alloc(?usize, self.tile_grid.count());
        errdefer allocator.free(distances);

        @memset(distances, null);

        var bfs_queue: std.Deque(usize) = try .initCapacity(allocator, self.tile_grid.count());
        defer bfs_queue.deinit(allocator);

        for (self.tile_grid.values(), 0..) |t, i| {
            if (t == .shelter) {
                distances[i] = 0;
                try bfs_queue.pushBackBounded(i);
            }
        }

        while (bfs_queue.popFront()) |curr| {
            const d = distances[curr].?;
            for (0..4) |n| {
                const direction: grid.Direction = @fromBackingInt(@intCast(n));
                const next_index = self.tile_grid.neighbourIndex(curr, direction) orelse continue;
                const tile = self.tile_grid.getAt(next_index) orelse continue;
                if (tile == .crystal) continue;
                if (distances[next_index] == null) {
                    distances[next_index] = d + 1;
                    try bfs_queue.pushBackBounded(next_index);
                }
            }
        }

        self.distance_to_shelter = distances;

        return distances;
    }

    fn moveToSheltersBroadcast(self: *@This(), allocator: Allocator) !usize {
        var robots: std.ArrayList(usize) = .empty;
        defer robots.deinit(allocator);

        const dist_to_shelter = try self.distanceToShelters(allocator);

        for (self.tile_grid.values(), 0..) |t, i| {
            if (t == .robot) {
                try robots.append(allocator, i);
            }
        }
        if (robots.items.len > MAX_ROBOTS) return error.TooManyRobots;
        for (robots.items) |r|
            if (dist_to_shelter[r] == null) return error.MissingShelter;

        const Position = struct {
            robots: [MAX_ROBOTS]usize,
            distance: usize,
        };

        const Context = struct {
            dist_to_shelter: []const ?usize,
            robots_count: usize,

            fn compare(context: @This(), a: Position, b: Position) std.math.Order {
                return std.math.order(context.distance(a), context.distance(b));
            }

            fn distance(context: @This(), p: Position) usize {
                var furthest: usize = 0;
                for (p.robots[0..context.robots_count]) |r| {
                    const d = context.dist_to_shelter[r] orelse unreachable;
                    if (d > furthest) furthest = d;
                }
                return furthest + p.distance;
            }
        };

        const robots_count = robots.items.len;
        var possible_positions: std.PriorityQueue(Position, Context, Context.compare) = .initContext(.{
            .dist_to_shelter = dist_to_shelter,
            .robots_count = robots_count,
        });
        defer possible_positions.deinit(allocator);

        var robots_array: [MAX_ROBOTS]usize = @splat(0);
        @memcpy(robots_array[0..robots_count], robots.items);

        try possible_positions.push(allocator, .{
            .robots = robots_array,
            .distance = 0,
        });

        var visited: std.AutoHashMapUnmanaged([MAX_ROBOTS]usize, void) = .empty;
        defer visited.deinit(allocator);

        while (possible_positions.pop()) |next| {
            if ((try visited.getOrPut(allocator, next.robots)).found_existing) continue;

            var all_shelters = true;
            for (next.robots[0..robots_count]) |c| {
                if (self.tile_grid.getAt(c).? != .shelter) {
                    all_shelters = false;
                    break;
                }
            }

            if (all_shelters) {
                return next.distance;
            }

            for (0..4) |n| {
                const direction: grid.Direction = @fromBackingInt(@intCast(n));
                var new_robots = next.robots;

                for (new_robots[0..robots_count]) |*robot| {
                    const move = self.tile_grid.neighbourIndex(robot.*, direction);
                    if (move) |m| {
                        if (self.tile_grid.getAt(m).? != .crystal) robot.* = m;
                    }
                }

                if (visited.contains(new_robots)) continue;

                try possible_positions.push(allocator, .{
                    .robots = new_robots,
                    .distance = next.distance + 1,
                });
            }
        }

        return error.NoSolution;
    }

    fn deinit(self: *@This(), allocator: Allocator) void {
        self.tile_grid.deinit(allocator);
        if (self.distance_to_shelter) |d| {
            allocator.free(d);
        }
    }
};

const Mazes = struct {
    mazes: []Maze,

    fn parse(allocator: Allocator, input: *std.Io.Reader) !@This() {
        var mazes: std.ArrayList(Maze) = .empty;
        errdefer {
            for (mazes.items) |*m| m.deinit(allocator);
            mazes.deinit(allocator);
        }
        while (input.peekByte()) |_| {
            try mazes.append(allocator, try .parse(allocator, input));
        } else |err| {
            if (err != error.EndOfStream) {
                return err;
            }
        }

        return .{ .mazes = try mazes.toOwnedSlice(allocator) };
    }

    fn moveToShelters(self: *const @This(), allocator: Allocator) !usize {
        var cost: usize = 1;
        for (self.mazes) |*maze| {
            cost *= try maze.moveToShelters(allocator);
        }
        return cost;
    }

    fn moveToSheltersBroadcast(self: *const @This(), allocator: Allocator) !usize {
        var cost: usize = 1;
        for (self.mazes) |*maze| {
            cost *= try maze.moveToSheltersBroadcast(allocator);
        }
        return cost;
    }

    fn deinit(self: *@This(), allocator: Allocator) void {
        for (self.mazes) |*maze| {
            maze.deinit(allocator);
        }
        allocator.free(self.mazes);
    }
};

pub fn run(allocator: Allocator, input: *std.Io.Reader, solution: *Solution) !void {
    var mazes: Mazes = try .parse(allocator, input);
    defer mazes.deinit(allocator);

    try solution.part1(try mazes.moveToShelters(allocator));
    try solution.part2(try mazes.moveToSheltersBroadcast(allocator));
}

test "example" {
    const example_input: []const u8 =
        \\###################
        \\#@#...#@....#@....#
        \\#.#.#.#.###.#.#####
        \\#...#.#.#.#.#.#...#
        \\#.#####.#.#.#.#.#.#
        \\#....S#...#S#...#S#
        \\###################
        \\
        \\#########################
        \\#@..#.#@....#@..#.#@....#
        \\#.###.#.#####.#.#.#####.#
        \\#.....#.#...#.#.#.#.#...#
        \\#####.#.#.###.###.#.#.###
        \\#....S#....S#....S#....S#
        \\#########################
        \\
        \\#########################
        \\#@..#...#@....#.#@......#
        \\#.#.#.#.#.#####.#.#.#####
        \\#.#...#.#.#.....#.#.....#
        \\#.#######.#.###.#.#####.#
        \\#...#...#.#...#.#.#...#.#
        \\#.#.#.###.###.#.#.###.#.#
        \\#.#....S#.....#S#...#..S#
        \\#########################
    ;

    try testing.assertSolutionOutput(
        run,
        example_input,
        "48384",
        std.fmt.comptimePrint("{}", .{21 * 16 * 34}),
    );
}
