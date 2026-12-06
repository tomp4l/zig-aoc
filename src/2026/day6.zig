const std = @import("std");
const Allocator = std.mem.Allocator;

const root = @import("../root.zig");
const Solution = root.Solution;
const testing = @import("../testing.zig");

const Id = u16;
const Links = struct {
    others: [4]Id = undefined,
    len: usize = 0,

    const empty: @This() = .{};

    fn addLink(self: *@This(), id: Id) !void {
        if (self.len == self.others.len) return error.OutOfSpace;
        self.others[self.len] = id;
        self.len += 1;
    }

    fn links(self: *const @This()) []const Id {
        return self.others[0..self.len];
    }

    fn remove(self: *const @This(), id: Id) @This() {
        var new = empty;

        for (self.links()) |link| {
            if (link != id) {
                new.addLink(link) catch unreachable;
            }
        }
        return new;
    }
};

const Connections = struct {
    connections: std.AutoArrayHashMapUnmanaged(Id, Links),

    fn parse(allocator: Allocator, input: *std.Io.Reader) !@This() {
        var connections: std.AutoArrayHashMapUnmanaged(Id, Links) = .empty;
        errdefer connections.deinit(allocator);

        while (input.takeDelimiterExclusive('\n')) |line| : (input.discardAll(1) catch {}) {
            if (std.mem.findScalar(u8, line, '-')) |index| {
                const id = try std.fmt.parseInt(Id, line[0..index], 10);

                var rest = std.mem.tokenizeScalar(u8, line[index + 1 ..], ',');

                while (rest.next()) |other_id_str| {
                    const other_id = try std.fmt.parseInt(Id, other_id_str, 10);

                    const id_entry = try connections.getOrPut(allocator, id);
                    if (!id_entry.found_existing) {
                        id_entry.value_ptr.* = .empty;
                    }
                    try id_entry.value_ptr.addLink(other_id);

                    const other_id_entry = try connections.getOrPut(allocator, other_id);
                    if (!other_id_entry.found_existing) {
                        other_id_entry.value_ptr.* = .empty;
                    }
                    try other_id_entry.value_ptr.addLink(id);
                }
            } else {
                return error.InvalidFormat;
            }
        } else |err| {
            switch (err) {
                error.EndOfStream => {},
                else => return err,
            }
        }

        return .{ .connections = connections };
    }

    fn clone(self: *const @This(), allocator: Allocator) !@This() {
        return .{ .connections = try self.connections.clone(allocator) };
    }

    fn nodeCount(self: *const @This()) usize {
        return self.connections.count();
    }

    fn nodes(self: *const @This()) []Id {
        return self.connections.keys();
    }

    fn links(self: *const @This(), id: Id) ?Links {
        return self.connections.get(id);
    }

    fn remove(self: *@This(), id: Id) void {
        if (self.connections.get(id)) |conn_links| {
            for (conn_links.links()) |link| {
                if (self.connections.getPtr(link)) |l| {
                    l.* = l.remove(id);
                }
            }
        }
        _ = self.connections.swapRemove(id);
    }

    fn firstNode(self: *const @This()) ?Id {
        if (self.nodeCount() == 0) return null;
        return self.connections.keys()[0];
    }

    fn deinit(self: *@This(), allocator: Allocator) void {
        self.connections.deinit(allocator);
    }
};

pub fn run(allocator: Allocator, input: *std.Io.Reader, solution: *Solution) !void {
    try runTargets(allocator, input, solution, .{
        .id1 = .{ .x = 47, .y = 30 },
        .id2 = .{ .x = 29, .y = 59 },
        .id3 = .{ .x = 56, .y = 35 },
        .search = 2026,
    });
}

const Targets = struct {
    id1: Coord,
    id2: Coord,
    id3: Coord,
    search: Id,
};

pub fn runTargets(allocator: Allocator, input: *std.Io.Reader, solution: *Solution, targets: Targets) !void {
    var connections = try Connections.parse(allocator, input);
    defer connections.deinit(allocator);

    try solution.part1(try part1(allocator, &connections));

    const coord = try part2(allocator, &connections, targets);
    var buffer: [16]u8 = undefined;
    try solution.part2(try std.fmt.bufPrint(
        &buffer,
        "{},{}",
        .{ coord.x, coord.y },
    ));
}

fn part1(allocator: Allocator, connections: *const Connections) !Id {
    var current_connections = try connections.clone(allocator);
    defer current_connections.deinit(allocator);

    while (current_connections.nodeCount() > 1) {
        var next_connections: std.ArrayList(Id) = .empty;
        defer next_connections.deinit(allocator);
        errdefer next_connections.deinit(allocator);

        for (current_connections.nodes()) |id| {
            const links = current_connections.links(id) orelse unreachable;
            if (links.len == 4) continue;

            try next_connections.append(allocator, id);
        }

        for (next_connections.items) |id| {
            current_connections.remove(id);
        }
    }

    if (current_connections.nodeCount() != 1) return error.InvalidConnections;

    return current_connections.firstNode().?;
}

const Coord = struct {
    x: isize,
    y: isize,

    fn move(self: @This(), direction: Direction) Coord {
        const v = direction.coord();
        return .{
            .x = self.x + v.x,
            .y = self.y + v.y,
        };
    }

    fn equals(self: @This(), other: @This()) bool {
        return self.x == other.x and self.y == other.y;
    }
};

const Grid = struct {
    coords: std.AutoArrayHashMapUnmanaged(Id, Coord) = .empty,

    const empty: @This() = .{};

    fn add(self: *@This(), allocator: Allocator, id: Id, coord: Coord) !void {
        try self.coords.put(allocator, id, coord);
    }

    fn get(self: *const @This(), id: Id) ?Coord {
        return self.coords.get(id);
    }

    fn translate(self: *@This(), coord: Coord) void {
        for (self.coords.values()) |*c| {
            c.x += coord.x;
            c.y += coord.y;
        }
    }

    fn flipX(self: *@This()) void {
        for (self.coords.values()) |*c| {
            c.x = -c.x;
        }
    }

    fn flipY(self: *@This()) void {
        for (self.coords.values()) |*c| {
            c.y = -c.y;
        }
    }

    fn rotate90(self: *@This()) void {
        for (self.coords.values()) |*c| {
            const prev = c.*;
            c.x = prev.y;
            c.y = -prev.x;
        }
    }

    fn deinit(self: *@This(), allocator: Allocator) void {
        self.coords.deinit(allocator);
    }

    fn debugPrint(self: *@This(), allocator: Allocator) !void {
        var min_x: isize = std.math.maxInt(isize);
        var min_y: isize = std.math.maxInt(isize);
        var max_x: isize = std.math.minInt(isize);
        var max_y: isize = std.math.minInt(isize);
        var all_coords: std.AutoHashMapUnmanaged(Coord, void) = .empty;
        defer all_coords.deinit(allocator);

        for (self.coords.values()) |c| {
            if (c.x > max_x) max_x = c.x;
            if (c.y > max_y) max_y = c.y;
            if (c.x < min_x) min_x = c.x;
            if (c.y < min_y) min_y = c.y;
            try all_coords.put(allocator, c, {});
        }

        for (0..@intCast(max_y - min_y + 1)) |dy| {
            for (0..@intCast(max_x - min_x + 1)) |dx| {
                if (all_coords.contains(.{
                    .x = min_x + @as(isize, @intCast(dx)),
                    .y = min_y + @as(isize, @intCast(dy)),
                })) {
                    std.debug.print("#", .{});
                } else {
                    std.debug.print(".", .{});
                }
            }
            std.debug.print("\n", .{});
        }
    }
};

const Direction = enum {
    down,
    right,
    up,
    left,

    fn coord(self: @This()) Coord {
        return switch (self) {
            .up => .{ .x = 0, .y = -1 },
            .right => .{ .x = 1, .y = 0 },
            .down => .{ .x = 0, .y = 1 },
            .left => .{ .x = -1, .y = 0 },
        };
    }

    fn next(self: @This()) @This() {
        return switch (self) {
            .up => .left,
            .right => .up,
            .down => .right,
            .left => .down,
        };
    }
};

fn part2(allocator: Allocator, connections: *const Connections, targets: Targets) !Coord {
    var start: ?Id = null;

    for (connections.nodes()) |n| {
        if (connections.links(n).?.len == 2) {
            start = n;
            break;
        }
    }
    if (start == null) return error.InvalidConnections;

    var current_connections = try connections.clone(allocator);
    defer current_connections.deinit(allocator);

    var current_id = start.?;
    var current_coord: Coord = .{ .x = 0, .y = 0 };
    var current_direction: Direction = .down;

    var grid = Grid.empty;
    defer grid.deinit(allocator);
    var corner = false;
    var moved_in = false;

    while (current_connections.nodeCount() > 1) {
        const links = current_connections.links(current_id) orelse unreachable;
        var next: ?Id = null;
        if (current_connections.nodeCount() == 1) {
            next = current_connections.firstNode();
        }

        var min_links: usize = 4;
        for (links.links()) |l| {
            const other_links = current_connections.links(l) orelse unreachable;
            if (other_links.len < min_links and grid.get(l) == null) {
                if (moved_in) {
                    const corner_links = connections.links(l) orelse unreachable;
                    const next_coord = current_coord.move(current_direction);

                    var consistent = false;
                    for (corner_links.links()) |c| {
                        if (grid.get(c)) |gc| {
                            const dy = @abs(next_coord.y - gc.y);
                            const dx = @abs(next_coord.x - gc.x);

                            if (current_direction == .down or current_direction == .up) {
                                if (dx == 1 and dy == 0) {
                                    consistent = true;
                                    break;
                                }
                            } else {
                                if (dx == 0 and dy == 1) {
                                    consistent = true;
                                    break;
                                }
                            }
                        }
                    }
                    if (!consistent) continue;
                }
                next = l;
                corner = other_links.len == 2;
                min_links = other_links.len;
            }
        }

        try grid.add(allocator, current_id, current_coord);

        if (next) |id| {
            current_coord = current_coord.move(current_direction);
            moved_in = false;

            if (corner) {
                current_direction = current_direction.next();
            }

            current_id = id;
        } else {
            current_direction = current_direction.next();
            current_coord = current_coord.move(current_direction);
            moved_in = true;

            for (grid.coords.keys()) |i| {
                current_connections.remove(i);
            }

            if (current_connections.nodeCount() == 1) {
                try grid.add(allocator, current_connections.firstNode().?, current_coord);
                break;
            }

            min_links = 4;
            for (links.links()) |l| {
                const other_links = current_connections.links(l) orelse continue;
                if (other_links.len < min_links and grid.get(l) == null) {
                    next = l;
                    min_links = other_links.len;
                }
            }
            if (next) |id| {
                current_id = id;
            } else {
                return error.InvalidConnections;
            }
        }
    }

    inline for (0..4) |_| {
        if (testGrid(&grid, targets)) |c| return c;
        grid.flipX();
        if (testGrid(&grid, targets)) |c| return c;
        grid.flipX();
        grid.rotate90();
    }

    try grid.debugPrint(allocator);

    return .{ .x = 0, .y = 0 };
}

fn testGrid(grid: *Grid, targets: Targets) ?Coord {
    const c1 = grid.get(1) orelse return null;
    const t1: Coord = .{
        .x = targets.id1.x - c1.x,
        .y = targets.id1.y - c1.y,
    };

    grid.translate(t1);

    const c2 = grid.get(2) orelse return null;
    const c3 = grid.get(3) orelse return null;

    if (c2.equals(targets.id2) and c3.equals(targets.id3)) {
        return grid.get(targets.search);
    }

    return null;
}

fn runExample(allocator: Allocator, input: *std.Io.Reader, solution: *Solution) !void {
    try runTargets(allocator, input, solution, .{
        .id1 = .{ .x = 11, .y = 20 },
        .id2 = .{ .x = 10, .y = 22 },
        .id3 = .{ .x = 12, .y = 20 },
        .search = 7,
    });
}

test "example" {
    // if (true) return error.SkipZigTest;

    const example_input: []const u8 =
        \\7-8
        \\6-9,8
        \\1-4,6
        \\5-7,6,2
        \\9-2,4
        \\3-1
        \\8-3
    ;

    try testing.assertSolutionOutput(
        runExample,
        example_input,
        "6",
        "12,22",
    );
}
