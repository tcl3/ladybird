test("a string that would be longer than the limit throws", () => {
    const half = "a".repeat(2 ** 29);

    expect(() => [half, half].join("")).toThrow(RangeError);
    expect(() => half.replace(/a/, half)).toThrow(RangeError);
    expect(() => JSON.stringify([half, half])).toThrow(RangeError);
});

test("an error message that quotes a long string is shortened", () => {
    const long = "a".repeat(2 ** 29);

    let error;
    try {
        "".normalize(long);
    } catch (caught) {
        error = caught;
    }
    expect(error instanceof RangeError).toBeTrue();
    expect(error.message.length).toBe(2 ** 29 - 1);
    expect(String(error).length).toBe("RangeError: ".length + 2 ** 29 - 1);
});
