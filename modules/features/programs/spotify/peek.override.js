/**
 * Spotify 1.2.95 caches each row's metadata (name, artists, artwork) and its hidden state for one
 * hour, even while the row is on screen and subscribed to updates. When an update then reaches such a
 * row, for example at a track change, the row re-reads its fields, finds the expired ones missing and
 * reloads them. The reload is answered from the subscription's latest value without refilling the
 * cache, which Spotify treats as an error: the main view shows "Something went wrong", or the rows
 * turn into placeholders while the renderer spins a CPU core.
 *
 * Replaces the cache read (`peek`) of those tables: a key missing from the cache reads the latest
 * value of its subscription batch. Keys subscribed within the same 10 ms share a batch, and the batch
 * stays active until all of them are unsubscribed. Cache entries still expire after an hour.
 *
 * Written for 1.2.95.453.
 */
(() => {
	/**
	 * One table of each class whose `peek` is replaced, with the name of its batcher property.
	 * `PODCAST_SUBSCRIPTIONS` is a direct instance of the class the other metadata tables extend.
	 * `CONTEXTUAL_BAN_STATE` (whether a track is hidden in a list) has a class of its own.
	 */
	const tables = {
		PODCAST_SUBSCRIPTIONS: "subscriptionBatcher",
		CONTEXTUAL_BAN_STATE: "_subscriptionBatcher",
	};

	/**
	 * The platform object is a prop of a component near the root of the React tree.
	 * Returns undefined until React has rendered that component.
	 */
	const findPlatform = () => {
		const root = document.querySelector("#main");
		let fiber = root?.[Object.keys(root).find((key) => key.startsWith("__reactContainer$"))];
		while (fiber && !fiber.memoizedProps?.platform?.getRegistry) fiber = fiber.child;
		return fiber?.memoizedProps.platform;
	};

	/**
	 * A `peek` that reads the cache, then the key's active batch, then `originalPeek`.
	 * `latestValue` is an empty array until the batch has received a value for the key.
	 */
	const withBatchFallback = (originalPeek, batcher) =>
		function (key) {
			const cached = this._data.get(key);
			if (cached !== undefined) return cached;
			const batch = this[batcher].activeBatchByKey.get(key);
			const latest = batch?.entriesPerKey.get(key).latestValue[0];
			return latest !== undefined ? latest : originalPeek.call(this, key);
		};

	/** `peek` is a method of each table's class, so it is replaced on the prototype. */
	const replacePeek = (platform) => {
		const registry = platform.getRegistry().resolve(Symbol.for("DataPool"));
		for (const [name, batcher] of Object.entries(tables)) {
			const prototype = Object.getPrototypeOf(registry.tables.get(name));
			prototype.peek = withBatchFallback(prototype.peek, batcher);
		}
	};

	/** The React tree exists a few seconds after the page loads. */
	const timer = setInterval(() => {
		const platform = findPlatform();
		if (!platform) return;
		clearInterval(timer);
		replacePeek(platform);
	}, 1000);
})();
