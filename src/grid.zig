const std = @import("std");
const Allocator = std.mem.Allocator;

pub const Direction = enum {
    up,
    down,
    left,
    right,
};

pub fn GridBuilder(T: type) type {
    return struct {
        cells: std.ArrayList(T) = .empty,
        width: ?usize = null,

        pub const empty: @This() = .{};

        pub fn grid(self: *@This(), allocator: Allocator) !Grid(T) {
            try self.nextRow();
            if (self.width) |w| {
                return .{ .cells = try self.cells.toOwnedSlice(allocator), .width = w };
            } else return error.NoWidth;
        }

        pub fn append(self: *@This(), allocator: Allocator, t: T) !void {
            try self.cells.append(allocator, t);
        }

        pub fn nextRow(self: *@This()) !void {
            if (self.width) |w| {
                if (self.cells.items.len % w != 0)
                    return error.UnevenRows;
            } else {
                if (self.cells.items.len == 0) return;
                self.width = self.cells.items.len;
            }
        }

        pub fn deinit(self: *@This(), allocator: Allocator) void {
            self.cells.deinit(allocator);
        }
    };
}

pub fn Grid(T: type) type {
    return struct {
        cells: []T,
        width: usize,

        pub fn deinit(self: *@This(), allocator: Allocator) void {
            allocator.free(self.cells);
        }

        pub fn values(self: *const @This()) []const T {
            return self.cells;
        }

        pub fn index(self: *const @This(), x: usize, y: usize) ?usize {
            if (x >= self.width) return null;
            const i = x + y * self.width;
            if (i < self.cells.len) return i else return null;
        }

        pub fn coord(self: *const @This(), i: usize) ?struct { x: usize, y: usize } {
            if (i >= self.cells.len) return null;

            return .{
                .x = i % self.width,
                .y = i / self.width,
            };
        }

        pub fn get(self: *const @This(), x: usize, y: usize) ?T {
            if (self.index(x, y)) |i| {
                return self.cells[i];
            } else {
                return null;
            }
        }

        pub fn getAt(self: *const @This(), i: usize) ?T {
            if (i >= self.cells.len) {
                return null;
            } else {
                return self.cells[i];
            }
        }

        pub fn neighbour(self: *const @This(), i: usize, dir: Direction) ?T {
            if (self.neighbourIndex(i, dir)) |n| {
                return self.getAt(n);
            } else {
                return null;
            }
        }

        pub fn neighbourIndex(self: *const @This(), i: usize, dir: Direction) ?usize {
            return switch (dir) {
                .up => if (i >= self.width) i - self.width else null,
                .down => if (i + self.width < self.count()) i + self.width else null,
                .left => if (i % self.width > 0) i - 1 else null,
                .right => if ((i + 1) % self.width > 0) i + 1 else null,
            };
        }

        pub fn setAt(self: *@This(), i: usize, t: T) !void {
            if (i >= self.cells.len) {
                return error.OutOfBounds;
            } else {
                self.cells[i] = t;
            }
        }

        pub fn count(self: *const @This()) usize {
            return self.cells.len;
        }
    };
}

test "neigbour index" {
    var data: [4]void = undefined;
    const g: Grid(void) = .{
        .cells = &data,
        .width = 2,
    };

    try std.testing.expectEqual(null, g.neighbourIndex(0, .up));
    try std.testing.expectEqual(null, g.neighbourIndex(0, .left));
    try std.testing.expectEqual(1, g.neighbourIndex(0, .right));
    try std.testing.expectEqual(2, g.neighbourIndex(0, .down));

    try std.testing.expectEqual(null, g.neighbourIndex(1, .up));
    try std.testing.expectEqual(0, g.neighbourIndex(1, .left));
    try std.testing.expectEqual(null, g.neighbourIndex(1, .right));
    try std.testing.expectEqual(3, g.neighbourIndex(1, .down));

    try std.testing.expectEqual(0, g.neighbourIndex(2, .up));
    try std.testing.expectEqual(null, g.neighbourIndex(2, .left));
    try std.testing.expectEqual(3, g.neighbourIndex(2, .right));
    try std.testing.expectEqual(null, g.neighbourIndex(2, .down));

    try std.testing.expectEqual(1, g.neighbourIndex(3, .up));
    try std.testing.expectEqual(2, g.neighbourIndex(3, .left));
    try std.testing.expectEqual(null, g.neighbourIndex(3, .right));
    try std.testing.expectEqual(null, g.neighbourIndex(3, .down));
}

test "index" {
    var data: [4]void = undefined;
    const g: Grid(void) = .{
        .cells = &data,
        .width = 2,
    };

    try std.testing.expectEqual(0, g.index(0, 0));
    try std.testing.expectEqual(1, g.index(1, 0));
    try std.testing.expectEqual(2, g.index(0, 1));
    try std.testing.expectEqual(3, g.index(1, 1));
    try std.testing.expectEqual(null, g.index(2, 0));
    try std.testing.expectEqual(null, g.index(0, 2));
}
