import Gio from 'gi://Gio';
import GLib from 'gi://GLib';
import {Extension} from 'resource:///org/gnome/shell/extensions/extension.js';

const BUS_NAME = 'com.starkad.Focus';
const OBJECT_PATH = '/com/starkad/Focus';
const IFACE_XML = `
<node>
  <interface name="com.starkad.Focus">
    <signal name="FocusChanged">
      <arg type="s" name="app_id"/>
      <arg type="s" name="wm_class"/>
    </signal>
    <method name="GetFocus">
      <arg type="s" name="app_id" direction="out"/>
      <arg type="s" name="wm_class" direction="out"/>
    </method>
  </interface>
</node>`;

export default class StarkadFocusExtension extends Extension {
    enable() {
        this._exported = Gio.DBusExportedObject.wrapJSObject(IFACE_XML, this);
        this._exported.export(Gio.DBus.session, OBJECT_PATH);
        this._owner = Gio.bus_own_name(Gio.BusType.SESSION, BUS_NAME, 0,
            null,
            () => this._emit(),
            null);
        this._focusHandler = global.display.connect('notify::focus-window', () => this._emit());
        this._emit();
    }

    disable() {
        if (this._focusHandler) {
            global.display.disconnect(this._focusHandler);
            this._focusHandler = 0;
        }
        if (this._owner) {
            Gio.bus_unown_name(this._owner);
            this._owner = 0;
        }
        if (this._exported) {
            this._exported.unexport();
            this._exported = null;
        }
    }

    _readFocus() {
        let appId = '';
        let wmClass = '';
        const win = global.display.focus_window;
        if (win) {
            try { wmClass = win.get_wm_class() || ''; } catch (e) {}
            try { appId = win.get_gtk_application_id() || ''; } catch (e) {}
            if (!appId) { try { appId = win.get_sandboxed_app_id() || ''; } catch (e) {} }
            if (!appId) { try { appId = win.get_wm_class_instance() || ''; } catch (e) {} }
            if (!appId) appId = wmClass;
        }
        return [appId, wmClass];
    }

    GetFocus() {
        return this._readFocus();
    }

    _emit() {
        if (!this._exported) return;
        const [appId, wmClass] = this._readFocus();
        this._exported.emit_signal('FocusChanged',
            new GLib.Variant('(ss)', [appId, wmClass]));
    }
}
