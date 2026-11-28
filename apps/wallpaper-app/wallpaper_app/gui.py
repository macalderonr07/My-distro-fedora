"""GUI (PyQt6) para elegir y aplicar fondos de Wallpaper Engine."""

import colorsys
import json
import os
import subprocess
import sys

from PyQt6.QtCore import QFileSystemWatcher, QSize, Qt, QTimer
from PyQt6.QtGui import QAction, QFont, QIcon
from PyQt6.QtWidgets import (
    QApplication,
    QCheckBox,
    QComboBox,
    QGroupBox,
    QHBoxLayout,
    QLabel,
    QLineEdit,
    QListWidget,
    QListWidgetItem,
    QMenu,
    QPushButton,
    QSlider,
    QVBoxLayout,
    QWidget,
)

from . import colors, engine, hypr
from .state import WORKSHOP_DIR, save_state


def hex_to_hsv(hex_str):
    hex_str = hex_str.lstrip("#")
    r, g, b = [int(hex_str[i : i + 2], 16) / 255.0 for i in (0, 2, 4)]
    return colorsys.rgb_to_hsv(r, g, b)


def hsv_to_hex(h, s, v):
    r, g, b = colorsys.hsv_to_rgb(h, s, v)
    return f"#{int(r*255):02x}{int(g*255):02x}{int(b*255):02x}"


def generate_dynamic_css(bg, accent):
    h, s, v = hex_to_hsv(bg)
    card_bg = hsv_to_hex(h, min(s, 0.25), max(0.10, v * 0.85))
    input_bg = hsv_to_hex(h, min(s, 0.20), max(0.18, v * 1.2))

    ha, sa, va = hex_to_hsv(accent)
    btn_text = "#11111b" if va > 0.5 else "#ffffff"

    return f"""
        QWidget {{ background-color: {bg}; color: #cdd6f4; font-size: 13px; }}
        QGroupBox {{ font-weight: bold; border: 1px solid #313244; border-radius: 8px; margin-top: 6px; padding-top: 10px; }}
        QGroupBox::title {{ subcontrol-origin: margin; left: 12px; padding: 0 6px; }}
        QLineEdit, QComboBox {{ background-color: {input_bg}; border: 1px solid #45475a; border-radius: 6px; padding: 6px; color: #cdd6f4; }}
        QLineEdit:focus, QComboBox:focus {{ border: 1px solid {accent}; }}
        QListWidget {{ background-color: {card_bg}; border: 1px solid #313244; border-radius: 8px; padding: 4px; }}
        QListWidget::item {{ border-radius: 8px; padding: 4px; margin-bottom: 4px; }}
        QListWidget::item:selected {{ background-color: {accent}; color: {btn_text}; font-weight: bold; }}
        QListWidget::item:hover:!selected {{ background-color: {input_bg}; }}
        QPushButton {{ background-color: {accent}; color: {btn_text}; font-weight: bold; border-radius: 6px; padding: 8px 16px; }}
        QPushButton:hover {{ opacity: 0.85; }}
        QCheckBox {{ color: #cdd6f4; spacing: 8px; }}
        QCheckBox::indicator {{ width: 16px; height: 16px; border-radius: 4px; border: 1px solid #45475a; background-color: {input_bg}; }}
        QCheckBox::indicator:checked {{ background-color: {accent}; border-color: {accent}; }}
        QSlider::groove:horizontal {{ height: 6px; background: {input_bg}; border-radius: 3px; }}
        QSlider::sub-page:horizontal {{ background: {accent}; border-radius: 3px; }}
        QSlider::handle:horizontal {{ background: {accent}; width: 14px; margin-top: -4px; margin-bottom: -4px; border-radius: 7px; }}
        QMenu {{ background-color: {card_bg}; border: 1px solid #45475a; border-radius: 6px; padding: 4px; }}
        QMenu::item {{ padding: 6px 16px; border-radius: 4px; color: #cdd6f4; }}
        QMenu::item:selected {{ background-color: {accent}; color: {btn_text}; font-weight: bold; }}
    """


class WallpaperApp(QWidget):

    def __init__(self):
        super().__init__()
        self.setWindowTitle("Wallpaper Engine Caelestia")
        self.resize(900, 720)

        main_layout = QHBoxLayout()
        main_layout.setContentsMargins(16, 16, 16, 16)
        main_layout.setSpacing(16)

        left_panel = QVBoxLayout()
        left_panel.setSpacing(12)

        system_box = QGroupBox("Sistema")
        system_lay = QVBoxLayout()
        self.chk_auto_color = QCheckBox("Sincronizar Colores")
        self.chk_auto_color.setChecked(True)
        system_lay.addWidget(self.chk_auto_color)
        system_box.setLayout(system_lay)
        left_panel.addWidget(system_box)

        age_box = QGroupBox("Clasificación")
        age_lay = QVBoxLayout()
        self.chk_everyone = QCheckBox("Everyone")
        self.chk_everyone.setChecked(True)
        self.chk_everyone.stateChanged.connect(self.filter_wallpapers)

        self.chk_questionable = QCheckBox("Questionable")
        self.chk_questionable.setChecked(True)
        self.chk_questionable.stateChanged.connect(self.filter_wallpapers)

        self.chk_mature = QCheckBox("Mature (+18)")
        self.chk_mature.setChecked(False)
        self.chk_mature.stateChanged.connect(self.filter_wallpapers)

        age_lay.addWidget(self.chk_everyone)
        age_lay.addWidget(self.chk_questionable)
        age_lay.addWidget(self.chk_mature)
        age_box.setLayout(age_lay)
        left_panel.addWidget(age_box)

        type_box = QGroupBox("Tipo de Wallpaper")
        type_lay = QVBoxLayout()
        self.chk_scene = QCheckBox("Escena (3D/2D)")
        self.chk_scene.setChecked(True)
        self.chk_scene.stateChanged.connect(self.filter_wallpapers)

        self.chk_video = QCheckBox("Video")
        self.chk_video.setChecked(True)
        self.chk_video.stateChanged.connect(self.filter_wallpapers)

        self.chk_web = QCheckBox("Web / App")
        self.chk_web.setChecked(True)
        self.chk_web.stateChanged.connect(self.filter_wallpapers)

        type_lay.addWidget(self.chk_scene)
        type_lay.addWidget(self.chk_video)
        type_lay.addWidget(self.chk_web)
        type_box.setLayout(type_lay)
        left_panel.addWidget(type_box)

        prop_box = QGroupBox("Propiedades")
        prop_lay = QVBoxLayout()
        self.chk_audio = QCheckBox("Solo con Audio")
        self.chk_audio.stateChanged.connect(self.filter_wallpapers)
        prop_lay.addWidget(self.chk_audio)
        prop_box.setLayout(prop_lay)
        left_panel.addWidget(prop_box)

        left_panel.addStretch()

        right_panel = QVBoxLayout()
        right_panel.setSpacing(12)

        self.search_input = QLineEdit()
        self.search_input.setPlaceholderText("🔍 Buscar por título...")
        self.search_input.textChanged.connect(self.filter_wallpapers)
        right_panel.addWidget(self.search_input)

        screen_lay = QHBoxLayout()
        screen_lay.addWidget(QLabel("Pantalla Target:"))
        self.screen_input = QComboBox()
        self.screen_input.addItems(hypr.monitor_names() + ["Todas las pantallas"])
        screen_lay.addWidget(self.screen_input)

        right_panel.addLayout(screen_lay)

        sliders_lay = QHBoxLayout()

        v_box_vol = QVBoxLayout()
        self.vol_label = QLabel("Volumen: 100%")
        self.vol_slider = QSlider(Qt.Orientation.Horizontal)
        self.vol_slider.setRange(0, 100)
        self.vol_slider.setValue(100)
        self.vol_slider.valueChanged.connect(
            lambda v: self.vol_label.setText(f"Volumen: {v}%")
        )
        v_box_vol.addWidget(self.vol_label)
        v_box_vol.addWidget(self.vol_slider)

        v_box_fps = QVBoxLayout()
        self.fps_label = QLabel("FPS: 60")
        self.fps_slider = QSlider(Qt.Orientation.Horizontal)
        self.fps_slider.setRange(15, 144)
        self.fps_slider.setValue(60)
        self.fps_slider.valueChanged.connect(
            lambda f: self.fps_label.setText(f"FPS: {f}")
        )
        v_box_fps.addWidget(self.fps_label)
        v_box_fps.addWidget(self.fps_slider)

        sliders_lay.addLayout(v_box_vol)
        sliders_lay.addLayout(v_box_fps)
        right_panel.addLayout(sliders_lay)

        self.list_widget = QListWidget()
        self.list_widget.setIconSize(QSize(96, 96))
        self.list_widget.setContextMenuPolicy(
            Qt.ContextMenuPolicy.CustomContextMenu
        )
        self.list_widget.customContextMenuRequested.connect(
            self.show_context_menu
        )
        right_panel.addWidget(self.list_widget)

        btn_lay = QHBoxLayout()
        self.btn_apply = QPushButton("Aplicar Fondo")
        self.btn_apply.clicked.connect(self.apply_wallpaper)
        btn_lay.addWidget(self.btn_apply)

        self.btn_stop = QPushButton("Detener Fondos")
        self.btn_stop.clicked.connect(self.stop_wallpapers)
        btn_lay.addWidget(self.btn_stop)

        right_panel.addLayout(btn_lay)

        main_layout.addLayout(left_panel, 1)
        main_layout.addLayout(right_panel, 2)

        self.setLayout(main_layout)

        font = QFont()
        font.setFamilies(
            ["JetBrains Mono", "Geist Mono", "Noto Sans", "sans-serif"]
        )
        self.setFont(font)

        self.apply_theme_colors("#181825", "#cba6f7")
        self.wallpapers_data = []
        self.load_wallpapers()
        self._setup_workshop_watcher()

    def show_context_menu(self, position):
        item = self.list_widget.itemAt(position)
        if not item:
            return

        wp_data = item.data(Qt.ItemDataRole.UserRole)
        path = wp_data["path"]

        menu = QMenu(self)
        action_copy = QAction("📋 Copiar Ruta de Carpeta", self)
        action_copy.triggered.connect(
            lambda: QApplication.clipboard().setText(path)
        )
        menu.addAction(action_copy)

        if wp_data["icon"]:
            action_copy_img = QAction("🖼️ Copiar Ruta de Imagen Preview", self)
            action_copy_img.triggered.connect(
                lambda: QApplication.clipboard().setText(wp_data["icon"])
            )
            menu.addAction(action_copy_img)

        action_open = QAction("📂 Abrir en Administrador de Archivos", self)
        action_open.triggered.connect(
            lambda: subprocess.Popen(["xdg-open", path])
        )
        menu.addAction(action_open)

        menu.exec(self.list_widget.mapToGlobal(position))

    def apply_theme_colors(self, bg, accent):
        css = generate_dynamic_css(bg, accent)
        self.setStyleSheet(css)

    def update_system_colors(self, raw_preview_path):
        """Sincroniza la paleta de Caelestia (+ pywal) con la preview.

        `caelestia wallpaper -f` ya regenera la paleta y la aplica en
        caliente; no hace falta matar ni reiniciar Quickshell.
        """
        img = colors.sync(raw_preview_path)
        if not img:
            print("[App Warning]: no se pudo procesar", raw_preview_path)
            return
        print("[Caelestia]: colores sincronizados ->", img)

    def save_state(self, path, preview, screen, vol, fps, auto_color):
        save_state(
            path=path,
            preview=preview,
            screen=screen,
            vol=vol,
            fps=fps,
            auto_color=auto_color,
        )

    def _setup_workshop_watcher(self):
        """Refleja descargas nuevas de la Workshop sin reiniciar la app.

        `linux-wallpaperengine`/Steam escriben el contenido del wallpaper en
        varios pasos (carpeta -> project.json -> preview); por eso se espera
        con un debounce antes de releer, en vez de recargar al primer evento.
        """
        self._reload_timer = QTimer(self)
        self._reload_timer.setSingleShot(True)
        self._reload_timer.setInterval(1500)
        self._reload_timer.timeout.connect(self.load_wallpapers)

        self.workshop_watcher = QFileSystemWatcher(self)
        if os.path.exists(WORKSHOP_DIR):
            self.workshop_watcher.addPath(WORKSHOP_DIR)
        self.workshop_watcher.directoryChanged.connect(
            self._on_workshop_dir_changed
        )

    def _on_workshop_dir_changed(self, path):
        if path not in self.workshop_watcher.directories() and os.path.exists(
            path
        ):
            self.workshop_watcher.addPath(path)
        self._reload_timer.start()

    def load_wallpapers(self):
        if not os.path.exists(WORKSHOP_DIR):
            return

        selected_item = self.list_widget.currentItem()
        selected_path = (
            selected_item.data(Qt.ItemDataRole.UserRole)["path"]
            if selected_item
            else None
        )

        self.wallpapers_data.clear()

        for item in os.listdir(WORKSHOP_DIR):
            path = os.path.join(WORKSHOP_DIR, item)
            if os.path.isdir(path):
                json_path = os.path.join(path, "project.json")
                title = item
                content_rating = "everyone"
                wp_type = "scene"
                has_audio = False

                if os.path.exists(json_path):
                    try:
                        with open(
                            json_path, "r", encoding="utf-8", errors="ignore"
                        ) as f:
                            data = json.load(f)
                            title = data.get("title", item)
                            content_rating = data.get(
                                "contentrating", "Everyone"
                            ).lower()
                            wp_type = data.get("type", "scene").lower()
                            has_audio = (
                                "general" in data
                                and data["general"].get("properties")
                            )
                    except:
                        pass

                preview_path = None
                for preview in [
                    "preview.png",
                    "preview.jpg",
                    "preview.jpeg",
                    "preview.gif",
                ]:
                    p_path = os.path.join(path, preview)
                    if os.path.exists(p_path) and os.path.isfile(p_path):
                        preview_path = p_path
                        break

                self.wallpapers_data.append(
                    {
                        "title": title,
                        "path": path,
                        "icon": preview_path,
                        "rating": content_rating,
                        "type": wp_type,
                        "has_audio": has_audio,
                    }
                )

        self.filter_wallpapers()

        if selected_path:
            for i in range(self.list_widget.count()):
                item = self.list_widget.item(i)
                if item.data(Qt.ItemDataRole.UserRole)["path"] == selected_path:
                    self.list_widget.setCurrentItem(item)
                    break

    def filter_wallpapers(self):
        self.list_widget.clear()
        query = self.search_input.text().lower().strip()

        for wp in self.wallpapers_data:
            if query and query not in wp["title"].lower():
                continue

            rating = wp["rating"]
            if rating == "everyone" and not self.chk_everyone.isChecked():
                continue
            if (
                rating in ["questionable", "skimpy"]
                and not self.chk_questionable.isChecked()
            ):
                continue
            if rating in ["mature", "nsfw"] and not self.chk_mature.isChecked():
                continue

            wp_type = wp["type"]
            if wp_type == "scene" and not self.chk_scene.isChecked():
                continue
            if wp_type == "video" and not self.chk_video.isChecked():
                continue
            if (
                wp_type in ["web", "application"]
                and not self.chk_web.isChecked()
            ):
                continue

            if self.chk_audio.isChecked() and not wp["has_audio"]:
                continue

            widget_item = QListWidgetItem(
                f"{wp['title']}  [{wp['rating'].upper()}]"
            )
            widget_item.setData(Qt.ItemDataRole.UserRole, wp)

            if wp["icon"]:
                widget_item.setIcon(QIcon(wp["icon"]))

            self.list_widget.addItem(widget_item)

    def stop_wallpapers(self):
        engine.stop_all()

    def apply_to_screen(self, screen_name, path, vol, fps):
        engine.launch(screen_name, path, vol, fps)

    def apply_wallpaper(self):
        item = self.list_widget.currentItem()
        if not item:
            return
        wp_data = item.data(Qt.ItemDataRole.UserRole)
        path = wp_data["path"]
        preview = wp_data["icon"]

        screen = self.screen_input.currentText()
        vol = self.vol_slider.value()
        fps = self.fps_slider.value()
        auto_color = self.chk_auto_color.isChecked()

        self.stop_wallpapers()

        if auto_color and preview:
            self.update_system_colors(preview)

        if screen == "Todas las pantallas":
            screens = hypr.monitor_names()
            for i, sc in enumerate(screens):
                current_vol = vol if i == 0 else 0
                self.apply_to_screen(sc, path, current_vol, fps)
        else:
            self.apply_to_screen(screen, path, vol, fps)

        # Guardar la selección actual
        self.save_state(path, preview, screen, vol, fps, auto_color)


def main(argv=None):
    app = QApplication(sys.argv)
    window = WallpaperApp()
    window.show()
    return app.exec()


if __name__ == "__main__":
    sys.exit(main())
