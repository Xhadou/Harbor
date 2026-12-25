/**
 * Keeps the demo apart from what a real Harbor on the same computer has stored: `localStorage`
 * lives in memory, and databases get names of their own. Harbor's sign-in store calls the
 * methods of `Storage.prototype` on `localStorage` directly, so those know the stand-in too.
 */
export function useOwnStorage(): Storage {
  const data = new Map<string, string>();
  const real = Storage.prototype;
  const original = {
    getItem: real.getItem,
    setItem: real.setItem,
    removeItem: real.removeItem,
    clear: real.clear,
    key: real.key,
  };

  const storage: Storage = new Proxy(Object.create(real) as Storage, {
    get(target, key) {
      if (key === "length") return data.size;
      if (typeof key === "symbol" || key in real) return Reflect.get(target, key) as unknown;
      return data.get(key);
    },
    set(_target, key, value) {
      data.set(String(key), String(value));
      return true;
    },
    has: (target, key) => data.has(String(key)) || key in target,
    deleteProperty(_target, key) {
      data.delete(String(key));
      return true;
    },
    ownKeys: () => [...data.keys()],
    getOwnPropertyDescriptor(_target, key) {
      const value = data.get(String(key));
      return value === undefined
        ? undefined
        : { value, writable: true, enumerable: true, configurable: true };
    },
  });

  real.getItem = function (key) {
    return this === storage ? (data.get(String(key)) ?? null) : original.getItem.call(this, key);
  };
  real.setItem = function (key, value) {
    if (this === storage) data.set(String(key), String(value));
    else original.setItem.call(this, key, value);
  };
  real.removeItem = function (key) {
    if (this === storage) data.delete(String(key));
    else original.removeItem.call(this, key);
  };
  real.clear = function () {
    if (this === storage) data.clear();
    else original.clear.call(this);
  };
  real.key = function (index) {
    return this === storage ? ([...data.keys()][index] ?? null) : original.key.call(this, index);
  };
  Object.defineProperty(window, "localStorage", { value: storage, configurable: true });

  const open = IDBFactory.prototype.open;
  const remove = IDBFactory.prototype.deleteDatabase;
  IDBFactory.prototype.open = function (name, version) {
    return open.call(this, `harbor-demo:${name}`, version);
  };
  IDBFactory.prototype.deleteDatabase = function (name) {
    return remove.call(this, `harbor-demo:${name}`);
  };
  return storage;
}
