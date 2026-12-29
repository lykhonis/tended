import { Plugin } from "@opencode/plugin/tui";
import manifest from "../package.json" with { type: "json" };

export default Plugin.define({ id: manifest.name, setup() {} });
