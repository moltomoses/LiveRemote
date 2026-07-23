import Live
from typing import Tuple
from .handler import AbletonOSCHandler

CHUNK_SIZE = 12
MAX_ITEMS = 500

class BrowserHandler(AbletonOSCHandler):
    """Exposes Live's library browser (the same API Push uses).

    Items are addressed by an integer index path rooted at the category list,
    e.g. (5, 0, 3) = Samples -> first folder -> fourth item. Children are
    delivered in chunks so replies stay under the UDP datagram size.
    """

    def __init__(self, manager):
        super().__init__(manager)
        self.class_identifier = "browser"

    def _browser(self):
        return Live.Application.get_application().browser

    def _categories(self):
        browser = self._browser()
        categories = [
            ("Sounds", browser.sounds),
            ("Drums", browser.drums),
            ("Instruments", browser.instruments),
            ("Audio Effects", browser.audio_effects),
            ("MIDI Effects", browser.midi_effects),
            ("Plug-Ins", browser.plugins),
            ("Samples", browser.samples),
            ("Packs", browser.packs),
            ("User Library", browser.user_library),
            ("Current Project", browser.current_project),
        ]
        try:
            for folder in browser.user_folders:
                categories.append((folder.name, folder))
        except Exception:
            pass
        return categories

    def _resolve(self, path):
        if not path:
            return None
        categories = self._categories()
        if path[0] < 0 or path[0] >= len(categories):
            return None
        item = categories[path[0]][1]
        for index in path[1:]:
            children = list(item.children)
            if index < 0 or index >= len(children):
                return None
            item = children[index]
        return item

    def init_api(self):
        def get_children(params: Tuple = ()):
            path = [int(p) for p in params]
            if not path:
                entries = [(name, 1, 0) for name, _ in self._categories()]
            else:
                item = self._resolve(path)
                if item is None:
                    return
                entries = []
                for child in list(item.children)[:MAX_ITEMS]:
                    is_loadable = bool(child.is_loadable)
                    navigable = bool(child.is_folder) or not is_loadable
                    entries.append((str(child.name), int(navigable), int(is_loadable)))

            total = len(entries)
            offset = 0
            while True:
                chunk = entries[offset:offset + CHUNK_SIZE]
                message = [len(path)] + path + [total, offset]
                for i, (name, navigable, loadable) in enumerate(chunk):
                    message += [offset + i, name, navigable, loadable]
                self.osc_server.send("/live/browser/children", tuple(message))
                offset += CHUNK_SIZE
                if offset >= total:
                    break

        def load_item(params: Tuple = ()):
            path = [int(p) for p in params]
            item = self._resolve(path)
            if item is not None and item.is_loadable:
                self._browser().load_item(item)
                return tuple(params) + ("ok",)
            return tuple(params) + ("error",)

        def preview_item(params: Tuple = ()):
            path = [int(p) for p in params]
            item = self._resolve(path)
            if item is None:
                self.logger.info("preview: path %s did not resolve" % (path,))
                return
            self.logger.info("preview: calling preview_item on '%s' (loadable=%s)"
                             % (item.name, getattr(item, "is_loadable", "?")))
            self._browser().preview_item(item)

        def stop_preview(params: Tuple = ()):
            self._browser().stop_preview()

        self.osc_server.add_handler("/live/browser/get/children", get_children)
        self.osc_server.add_handler("/live/browser/load", load_item)
        self.osc_server.add_handler("/live/browser/preview", preview_item)
        self.osc_server.add_handler("/live/browser/stop_preview", stop_preview)
