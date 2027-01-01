+++
title = "fixture"
+++

The body.

# One

## Two

See [one](#one).

```zig
{{ load_data(path="examples/hello.zig", format="plain") | trim_end }}
```

<details>
<summary>See the result</summary>

The value of `hello` is `world`.

</details>
