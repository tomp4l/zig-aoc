pub const Colour = enum {
    red,
    orange,
    yellow,
    green,
    blue,
    violet,

    pub fn parse(c: u8) !@This() {
        return switch (c) {
            'r' => .red,
            'o' => .orange,
            'y' => .yellow,
            'g' => .green,
            'b' => .blue,
            'v' => .violet,
            else => error.InvalidColour,
        };
    }

    pub const size: usize = @typeInfo(Colour).@"enum".field_names.len;
};
