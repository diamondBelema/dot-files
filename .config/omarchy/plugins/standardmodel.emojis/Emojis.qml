import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Effects
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "EmojiSearch.js" as EmojiSearch

Item {
  id: root

  property string omarchyPath: Quickshell.env("OMARCHY_PATH")
  property var shell: null
  property var manifest: null

  property bool opened: false
  property string filterText: ""
  property int selectedIndex: 0
  property bool cursorActive: false
  property var emojis: []
  property bool emojisLoaded: false
  property var filteredEmojis: []

  // Shares the [menu] surface tokens — themes that style the menu also
  // style emojis. Selected-cell colors composed in the
  // singleton so consumers drop them straight into Rectangle bindings.
  property color background: Commons.Color.menu.background
  property color foreground: Commons.Color.menu.text
  property color border: Commons.Color.menu.border
  property var borderSpec: Border.surfaceSpec("menu", "border", border, Math.max(1, Style.space(2)))
  property color scrim: Commons.Color.menu.scrim
  property color selectedBackground: Commons.Color.menu.selectedBackground
  property color selectedText: Commons.Color.menu.selectedText
  readonly property int cornerRadius: Style.cornerRadius
  property string fontFamily: Style.font.menuFamily
  property int contentMargin: Style.spacing.panelPadding
  property int headerHeight: Math.max(Style.space(34), Style.font.title + Style.spacing.controlPaddingY * 2)
  property int contentSpacing: Style.spacing.md
  // Shared with the menu, app grid, and clipboard: fixed outer width plus a
  // fixed wallpaper rail. Only the height follows the content.
  readonly property int sharedCardWidth: Math.min(Style.space(1000), panel.width - Style.gapsOut * 2)
  property int cardWidth: root.sharedCardWidth - (root.previewVisible ? root.previewGap + root.previewWidth : 0)
  property int cardHeight: root.dynamicCardHeight

  property int cellWidth: Math.max(Style.space(44), Style.font.display + Style.spacing.md)
  property int cellHeight: Math.max(Style.space(44), Style.font.display + Style.spacing.md)
  property int columns: Math.max(1, Math.floor((cardWidth - contentMargin * 2) / cellWidth))

  readonly property int maxCardHeight: Math.min(Style.space(500), panel.height - Style.gapsOut * 2)
  readonly property int maxGridRows: Math.max(2, Math.floor((maxCardHeight - contentMargin * 2 - headerHeight - contentSpacing) / cellHeight))
  readonly property int gridRows: Math.max(2, Math.min(maxGridRows, Math.ceil(root.filteredEmojis.length / columns)))
  readonly property int dynamicCardHeight: Math.min(maxCardHeight, contentMargin * 2 + headerHeight + contentSpacing + gridRows * cellHeight)

  // ---- wallpaper preview -------------------------------------------------
  // Same pane as the menu clone: the current wallpaper sits beside the emoji
  // grid, cropped into the card's corner radius, with the theme name on a
  // gradient strip. It re-resolves on every open so a theme switch shows.
  readonly property string stateHome: Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")
  readonly property string backgroundLink: root.stateHome + "/omarchy/current/background"
  readonly property string themeNamePath: root.stateHome + "/omarchy/current/theme.name"
  property string previewPath: ""
  property string previewTheme: ""
  readonly property bool previewVideo: Util.isVideoPath(root.previewPath)
  property int previewWidth: Style.space(320)
  property int previewGap: Style.space(12)
  readonly property bool previewVisible: root.sharedCardWidth > root.previewGap + root.previewWidth + Style.space(280)

  function prettyThemeName(raw) {
    return String(raw || "").split(/[-_]/).map(function(part) {
      return part ? part.charAt(0).toUpperCase() + part.slice(1) : part
    }).join(" ")
  }

  // The state symlink is repointed by a theme switch, so follow it each open.
  function refreshWallpaper() {
    if (previewProc.running) return
    previewProc.collected = ""
    previewProc.command = ["bash", "-c",
      "readlink -f -- " + Util.shellQuote(root.backgroundLink) + "; " +
      "cat -- " + Util.shellQuote(root.themeNamePath) + " 2>/dev/null"]
    previewProc.running = true
  }

  Component.onCompleted: root.refreshWallpaper()

  function open(payloadJson) {
    root.opened = true
    root.filterText = ""
    root.selectedIndex = 0
    root.cursorActive = true
    root.refreshWallpaper()
    root.rebuildDisplay()
    Qt.callLater(function() { keyCatcher.forceActiveFocus() })
  }

  function close() {
    root.opened = false
  }

  function dismiss() {
    root.opened = false
    if (root.shell && typeof root.shell.hide === "function")
      root.shell.hide((root.manifest && root.manifest.id) || "omarchy.emojis")
  }

  function toggle() {
    if (root.opened) root.dismiss()
    else root.open("{}")
  }

  function loadEmojis(raw) {
    root.emojis = EmojiSearch.parseEmojis(raw)
    root.emojisLoaded = true
    if (root.opened) root.rebuildDisplay()
  }

  function rebuildDisplay() {
    pointerGate.reset()
    var out = EmojiSearch.filterEmojis(root.emojis, root.filterText, 1000)
    root.filteredEmojis = out

    if (out.length === 0) selectedIndex = 0
    else if (selectedIndex >= out.length) selectedIndex = out.length - 1
    else if (selectedIndex < 0) selectedIndex = 0
    cursorActive = out.length > 0

    Qt.callLater(function() {
      if (root.filteredEmojis.length > 0) resultGrid.positionViewAtIndex(root.selectedIndex, GridView.Contain)
    })
  }

  function select(delta) {
    var count = root.filteredEmojis.length
    if (count === 0) return
    pointerGate.reset()
    if (!cursorActive) {
      cursorActive = true
      selectedIndex = delta < 0 ? count - 1 : 0
    } else {
      selectedIndex = (selectedIndex + delta + count) % count
    }
    resultGrid.positionViewAtIndex(selectedIndex, GridView.Contain)
  }

  function selectRow(delta) {
    var count = root.filteredEmojis.length
    if (count === 0) return
    pointerGate.reset()
    if (!cursorActive) {
      cursorActive = true
      selectedIndex = delta < 0 ? count - 1 : 0
      resultGrid.positionViewAtIndex(selectedIndex, GridView.Contain)
      return
    }
    var newIndex = selectedIndex + delta * columns
    if (newIndex < 0) newIndex = 0
    if (newIndex >= count) newIndex = count - 1
    selectedIndex = newIndex
    resultGrid.positionViewAtIndex(selectedIndex, GridView.Contain)
  }

  function selectPage(delta) {
    var count = root.filteredEmojis.length
    if (count === 0) return
    pointerGate.reset()
    if (!cursorActive) {
      cursorActive = true
      selectedIndex = delta < 0 ? count - 1 : 0
      resultGrid.positionViewAtIndex(selectedIndex, GridView.Contain)
      return
    }
    var visibleRows = Math.max(1, Math.floor(resultGrid.height / cellHeight))
    var newIndex = selectedIndex + delta * columns * visibleRows
    if (newIndex < 0) newIndex = 0
    if (newIndex >= count) newIndex = count - 1
    selectedIndex = newIndex
    resultGrid.positionViewAtIndex(selectedIndex, GridView.Contain)
  }

  function setFilter(nextFilter) {
    root.filterText = nextFilter
    root.selectedIndex = 0
    root.cursorActive = true
    root.rebuildDisplay()
  }

  function activateIndex(index) {
    if (index < 0 || index >= root.filteredEmojis.length) return
    root.applySelected(root.filteredEmojis[index].e)
  }

  function applySelected(emoji) {
    if (!emoji) return
    root.dismiss()
    Quickshell.execDetached([root.omarchyPath + "/bin/omarchy-menu-emoji-insert", emoji])
  }

  PointerMoveGate {
    id: pointerGate
    referenceItem: card
  }

  FileView {
    path: root.omarchyPath + "/shell/plugins/emojis/emojis.json"
    onLoaded: root.loadEmojis(text())
  }

  // First line: the resolved wallpaper path. Second: the theme name.
  Process {
    id: previewProc
    property string collected: ""
    stdout: SplitParser {
      onRead: function(data) { previewProc.collected += data + "\n" }
    }
    onExited: function() {
      var lines = previewProc.collected.split("\n")
      root.previewPath = String(lines[0] || "").trim()
      root.previewTheme = String(lines[1] || "").trim()
      previewProc.collected = ""
    }
  }

  OverlayWindow {
    id: panel
    shown: root.opened
    WlrLayershell.namespace: "omarchy-emojis"

    Rectangle {
      anchors.fill: parent
      color: root.scrim
    }

    MouseArea {
      anchors.fill: parent
      onClicked: root.dismiss()
    }

    BorderSurface {
      id: card
      width: root.cardWidth + (root.previewVisible ? root.previewGap + root.previewWidth : 0)
      height: root.cardHeight
      radius: root.cornerRadius
      anchors.centerIn: parent
      color: root.background
      borderSpec: root.borderSpec
      padding: root.contentMargin

      MouseArea { anchors.fill: parent; onClicked: {} }

      Item {
        id: keyCatcher
        anchors.fill: parent
        focus: true

        Keys.priority: Keys.BeforeItem
        Keys.onPressed: function(event) {
          if (event.key === Qt.Key_Escape) {
            if (root.filterText) root.setFilter("")
            else root.dismiss()
            event.accepted = true
          } else if (Util.editsFilter(event, root.filterText)) {
            root.setFilter(Util.editedFilter(event, root.filterText))
            event.accepted = true
          } else if (Util.readingKey(event) === Qt.Key_Left) {
            root.select(-1)
            event.accepted = true
          } else if (Util.readingKey(event) === Qt.Key_Right) {
            root.select(1)
            event.accepted = true
          } else if (event.key === Qt.Key_Up) {
            root.selectRow(-1)
            event.accepted = true
          } else if (event.key === Qt.Key_Down) {
            root.selectRow(1)
            event.accepted = true
          } else if (event.key === Qt.Key_PageUp) {
            root.selectPage(-1)
            event.accepted = true
          } else if (event.key === Qt.Key_PageDown) {
            root.selectPage(1)
            event.accepted = true
          } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            if (root.cursorActive) root.activateIndex(root.selectedIndex)
            else if (root.filteredEmojis.length > 0) root.cursorActive = true
            event.accepted = true
          } else if (event.text && event.text.length === 1 && event.text.charCodeAt(0) >= 32 && event.text.charCodeAt(0) !== 127) {
            root.setFilter(root.filterText + event.text)
            event.accepted = true
          }
        }
      }

      Column {
        anchors.fill: parent
        anchors.topMargin: card.contentTopInset
        anchors.rightMargin: card.contentRightInset + (root.previewVisible ? root.previewGap + root.previewWidth : 0)
        anchors.bottomMargin: card.contentBottomInset
        anchors.leftMargin: card.contentLeftInset
        spacing: root.contentSpacing

        Rectangle {
          width: parent.width
          height: root.headerHeight
          radius: root.cornerRadius
          color: "transparent"

          Text {
            textFormat: Text.PlainText
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            text: root.filterText || Commons.I18n.t("emojis.search")
            color: root.foreground
            opacity: root.filterText ? 1 : 0.58
            font.family: root.fontFamily
            font.pixelSize: Style.font.heading
            elide: Text.ElideRight
          }
        }

        Item {
          width: parent.width
          height: parent.height - root.headerHeight - root.contentSpacing

          GridView {
            id: resultGrid
            objectName: "emojiGrid"
            anchors.fill: parent
            model: root.filteredEmojis
            clip: true
            cellWidth: root.cellWidth
            cellHeight: root.cellHeight
            boundsBehavior: Flickable.StopAtBounds

            WheelHandler {
              acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
              target: null
              onWheel: function(event) {
                var delta = event.pixelDelta.y * Style.touchpadScrollFactor || event.angleDelta.y / 120 * root.cellHeight * 3
                if (delta === 0) return
                pointerGate.reset()
                var bottom = resultGrid.originY + Math.max(0, resultGrid.contentHeight - resultGrid.height)
                resultGrid.contentY = Math.max(resultGrid.originY, Math.min(bottom, resultGrid.contentY - delta))
                event.accepted = true
              }
            }

            delegate: Rectangle {
              required property int index
              required property var modelData

              readonly property bool hasCursor: root.cursorActive && index === root.selectedIndex

              width: root.cellWidth
              height: root.cellHeight
              radius: root.cornerRadius
              color: hasCursor ? root.selectedBackground : "transparent"

              Text {
                textFormat: Text.PlainText
                text: parent.modelData.e
                font.family: root.fontFamily
                font.pixelSize: Style.font.display
                anchors.centerIn: parent
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
              }

              MouseArea {
                id: mouseArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onPositionChanged: function(mouse) {
                  if (!pointerGate.moved(mouseArea, mouse)) return
                  root.cursorActive = true
                  root.selectedIndex = index
                }
                onClicked: {
                  root.cursorActive = true
                  root.selectedIndex = index
                  root.activateIndex(index)
                }
              }
            }
          }

          Column {
            anchors.centerIn: parent
            width: parent.width - 2 * root.contentMargin
            spacing: Style.space(8)
            visible: root.emojisLoaded && root.filteredEmojis.length === 0

            Text {
              text: "󰈉"
              color: root.selectedText
              opacity: 0.8
              font.family: root.fontFamily
              font.pixelSize: Style.font.displayLarge
              horizontalAlignment: Text.AlignHCenter
              width: parent.width
            }

            Text {
              textFormat: Text.PlainText
              text: Commons.I18n.t("emojis.noMatches").arg(root.filterText)
              color: root.foreground
              opacity: 0.7
              font.family: root.fontFamily
              font.pixelSize: Style.font.title
              horizontalAlignment: Text.AlignHCenter
              width: parent.width
              elide: Text.ElideRight
            }
          }
        }
      }

      // Current wallpaper, cropped into a rounded pane beside the grid.
      Item {
        id: wallpaperPane
        visible: root.previewVisible
        anchors.top: parent.top
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.topMargin: card.contentTopInset
        anchors.rightMargin: card.contentRightInset
        anchors.bottomMargin: card.contentBottomInset
        width: root.previewWidth

        // Round mask: an Image cannot clip itself to a radius.
        Rectangle {
          id: wallpaperMask
          anchors.fill: parent
          visible: false
          layer.enabled: true
          radius: root.cornerRadius
          color: "black"
        }

        Item {
          anchors.fill: parent
          layer.enabled: true
          layer.effect: MultiEffect {
            maskEnabled: true
            maskSource: wallpaperMask
          }

          Rectangle {
            anchors.fill: parent
            color: Util.alpha(root.foreground, 0.06)
          }

          Image {
            id: wallpaperImage
            anchors.fill: parent
            visible: root.previewPath.length > 0 && !root.previewVideo
            source: visible ? Util.fileUrl(root.previewPath) : ""
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            cache: false
            sourceSize.width: width * Screen.devicePixelRatio
            sourceSize.height: height * Screen.devicePixelRatio
          }

          Column {
            anchors.centerIn: parent
            spacing: Style.space(10)
            visible: root.previewPath.length === 0 || root.previewVideo

            Text {
              textFormat: Text.PlainText
              text: root.previewVideo ? "󰕧" : "󰋩"
              color: root.foreground
              opacity: 0.7
              font.family: root.fontFamily
              font.pixelSize: Style.font.displayLarge
              horizontalAlignment: Text.AlignHCenter
              width: parent.width
            }

            Text {
              textFormat: Text.PlainText
              text: root.previewVideo ? "Video wallpaper" : "Wallpaper unavailable"
              color: root.foreground
              opacity: 0.6
              font.family: root.fontFamily
              font.pixelSize: Style.font.body
              horizontalAlignment: Text.AlignHCenter
              width: parent.width
            }
          }

          Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: Math.min(parent.height * 0.45, Style.space(140))
            visible: root.previewTheme.length > 0 && root.previewPath.length > 0
            gradient: Gradient {
              GradientStop { position: 0; color: Util.alpha(root.background, 0) }
              GradientStop { position: 1; color: Util.alpha(root.background, 0.92) }
            }
          }

          Text {
            textFormat: Text.PlainText
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.margins: Style.space(14)
            visible: root.previewTheme.length > 0 && root.previewPath.length > 0
            text: root.prettyThemeName(root.previewTheme)
            color: root.foreground
            font.family: root.fontFamily
            font.pixelSize: Style.font.heading
            font.weight: Font.Medium
            elide: Text.ElideRight
          }
        }

        Rectangle {
          anchors.fill: parent
          radius: root.cornerRadius
          color: "transparent"
          border.color: Util.alpha(root.foreground, 0.16)
          border.width: Math.max(1, Style.spacing.hairline)
        }
      }
    }
  }
}
