const std = @import("std");
const Allocator = std.mem.Allocator;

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

const Coord = struct {
    x: u16,
    y: u16,
};

const Direction = enum {
    up,
    down,
    left,
    right,

    fn move(self: @This(), coord: Coord) Coord {
        return switch (self) {
            .up => .{ .x = coord.x, .y = coord.y - 1 },
            .down => .{ .x = coord.x, .y = coord.y + 1 },
            .left => .{ .x = coord.x - 1, .y = coord.y },
            .right => .{ .x = coord.x + 1, .y = coord.y },
        };
    }
};

const Maze = struct {
    tiles: std.AutoArrayHashMapUnmanaged(Coord, Tile),

    const MAX_ROBOTS = 12;

    fn parse(allocator: Allocator, input: *std.Io.Reader) !@This() {
        var tiles: std.AutoArrayHashMapUnmanaged(Coord, Tile) = .empty;
        errdefer tiles.deinit(allocator);

        var has_prev = false;
        var x: u16 = 0;
        var y: u16 = 0;
        while (input.takeByte()) |b| {
            if (b == '\n') {
                if (!has_prev) {
                    break;
                } else {
                    x = 0;
                    y += 1;
                    has_prev = false;
                    continue;
                }
            }
            has_prev = true;
            try tiles.put(allocator, .{ .x = x, .y = y }, Tile.parse(b) orelse return error.InvalidTile);
            x += 1;
        } else |err| {
            if (err != error.EndOfStream) {
                return err;
            }
        }

        return .{ .tiles = tiles };
    }

    fn moveToShelters(self: *const @This(), allocator: Allocator) !usize {
        var distance: usize = 0;

        var dist_to_shelter = try self.distanceToShelters(allocator);
        defer dist_to_shelter.deinit(allocator);

        for (self.tiles.keys(), self.tiles.values()) |c, t| {
            if (t == .robot) {
                distance += dist_to_shelter.get(c).?;
            }
        }

        return distance;
    }

    fn distanceToShelters(self: *const @This(), allocator: Allocator) !std.AutoHashMapUnmanaged(Coord, usize) {
        var dist_to_shelter: std.AutoHashMapUnmanaged(Coord, usize) = .empty;
        errdefer dist_to_shelter.deinit(allocator);

        var bfs_queue: std.Deque(Coord) = try .initCapacity(allocator, self.tiles.count());
        defer bfs_queue.deinit(allocator);

        for (self.tiles.keys(), self.tiles.values()) |c, t| {
            if (t == .shelter) {
                try dist_to_shelter.put(allocator, c, 0);
                try bfs_queue.pushBackBounded(c);
            }
        }

        while (bfs_queue.popFront()) |curr| {
            const d = dist_to_shelter.get(curr).?;
            for (0..4) |n| {
                const direction: Direction = @fromBackingInt(@intCast(n));
                const next_coord = direction.move(curr);
                const tile = self.tiles.get(next_coord) orelse continue;
                if (tile == .crystal) continue;
                if (!dist_to_shelter.contains(next_coord)) {
                    try dist_to_shelter.put(allocator, next_coord, d + 1);
                    try bfs_queue.pushBackBounded(next_coord);
                }
            }
        }

        return dist_to_shelter;
    }

    fn moveToSheltersBroadcast(self: *const @This(), allocator: Allocator) !usize {
        var robots: std.ArrayList(Coord) = .empty;
        defer robots.deinit(allocator);

        var dist_to_shelter = try self.distanceToShelters(allocator);
        defer dist_to_shelter.deinit(allocator);

        for (self.tiles.keys(), self.tiles.values()) |c, t| {
            if (t == .robot) {
                try robots.append(allocator, c);
            }
        }
        if (robots.items.len > MAX_ROBOTS) return error.TooManyRobots;

        const Position = struct {
            robots: [MAX_ROBOTS]Coord,
            distance: usize,
        };

        const Context = struct {
            dist_to_shelter: *const std.AutoHashMapUnmanaged(Coord, usize),
            robots_count: usize,

            fn compare(context: @This(), a: Position, b: Position) std.math.Order {
                return std.math.order(context.distance(a), context.distance(b));
            }

            fn distance(context: @This(), p: Position) usize {
                var furthest: usize = 0;
                for (p.robots[0..context.robots_count]) |r| {
                    const d = context.dist_to_shelter.get(r) orelse unreachable;
                    if (d > furthest) furthest = d;
                }
                return furthest + p.distance;
            }
        };

        const robots_count = robots.items.len;
        var possible_positions: std.PriorityQueue(Position, Context, Context.compare) = .initContext(.{
            .dist_to_shelter = &dist_to_shelter,
            .robots_count = robots_count,
        });
        defer possible_positions.deinit(allocator);

        var robots_array: [MAX_ROBOTS]Coord = @splat(.{ .x = 0, .y = 0 });
        @memcpy(robots_array[0..robots_count], robots.items);

        try possible_positions.push(allocator, .{
            .robots = robots_array,
            .distance = 0,
        });

        var visited: std.AutoHashMapUnmanaged([MAX_ROBOTS]Coord, void) = .empty;
        defer visited.deinit(allocator);

        while (possible_positions.pop()) |next| {
            if ((try visited.getOrPut(allocator, next.robots)).found_existing) continue;

            var all_shelters = true;
            for (next.robots[0..robots_count]) |c| {
                if (self.tiles.get(c).? != .shelter) {
                    all_shelters = false;
                    break;
                }
            }

            if (all_shelters) {
                return next.distance;
            }

            for (0..4) |n| {
                const direction: Direction = @fromBackingInt(@intCast(n));
                var new_robots = next.robots;

                for (new_robots[0..robots_count]) |*robot| {
                    const move = direction.move(robot.*);
                    if (self.tiles.get(move).? != .crystal) robot.* = move;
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
        self.tiles.deinit(allocator);
    }
};

const Mazes = struct {
    mazes: []Maze,

    fn parse(allocator: Allocator, input: *std.Io.Reader) !@This() {
        var mazes: std.ArrayList(Maze) = .empty;
        errdefer mazes.deinit(allocator);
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
        for (self.mazes) |maze| {
            cost *= try maze.moveToShelters(allocator);
        }
        return cost;
    }

    fn moveToSheltersBroadcast(self: *const @This(), allocator: Allocator) !usize {
        var cost: usize = 1;
        for (self.mazes) |maze| {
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
