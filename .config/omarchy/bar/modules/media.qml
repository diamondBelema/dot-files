import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Now-playing for the bar: a compact title beside the workspaces capsule that
// opens a detail card on click. The spectrum comes from cava, which is fed the
// default sink and read back as one ASCII frame per line.
BarWidget {
  id: root
  moduleName: "media"

  readonly property var players: Mpris.players ? Mpris.players.values : []
  property string preferredKey: ""

  // The bar facade may be null during a reload; keep local fallbacks so the
  // row still paints with the theme colors.
  readonly property color barForeground: bar ? bar.barForeground : Commons.Color.foreground
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family

  function playerKey(player) {
    if (!player) return ""
    return String(player.dbusName || player.desktopEntry || player.identity || "")
  }

  function hasMetadata(player) {
    return !!player && !!(player.trackTitle || player.trackArtist || player.identity)
  }

  // Prefer the player that is actually playing, then the one the user picked in
  // the card, then any player with track metadata.
  readonly property var activePlayer: {
    var playing = null
    var chosen = null
    var fallback = null
    var want = String(root.preferredKey || "")
    for (var i = 0; i < root.players.length; i++) {
      var p = root.players[i]
      if (!p) continue
      if (!fallback && root.hasMetadata(p)) fallback = p
      if (want !== "" && root.playerKey(p) === want) chosen = p
      if (p.isPlaying && root.hasMetadata(p)) { playing = p; break }
    }
    return chosen || playing || fallback
  }

  readonly property var sourcePlayers: {
    var list = []
    for (var i = 0; i < root.players.length; i++) {
      var p = root.players[i]
      if (root.hasMetadata(p)) list.push(p)
    }
    return list
  }

  readonly property string title: activePlayer ? (activePlayer.trackTitle || "") : ""
  readonly property string artist: activePlayer ? (activePlayer.trackArtist || "") : ""
  readonly property string album: activePlayer ? (activePlayer.trackAlbum || "") : ""
  readonly property string identity: activePlayer ? (activePlayer.identity || activePlayer.desktopEntry || "") : ""
  readonly property bool isPlaying: !!activePlayer && !!activePlayer.isPlaying
  readonly property bool hasMedia: root.hasMetadata(activePlayer)
  readonly property bool canSeek: !!activePlayer && !!activePlayer.canSeek && !!activePlayer.lengthSupported
  readonly property real length: activePlayer ? Number(activePlayer.length || 0) : 0
  readonly property real position: activePlayer ? Number(activePlayer.position || 0) : 0
  readonly property real progress: root.length > 0 ? Math.max(0, Math.min(1, root.position / root.length)) : 0

  property bool detailOpen: false
  function close() { root.detailOpen = false }

  ShellIpc {
    target: "standardmodel.media"

    function open(): void { root.detailOpen = true }
    function close(): void { root.detailOpen = false }
    function toggle(): void { root.detailOpen = !root.detailOpen }
  }

  property real maxLabelWidth: 80
  visible: root.hasMedia
  implicitWidth: root.hasMedia ? row.implicitWidth : 0
  implicitHeight: barSize

  function timeText(seconds) {
    var total = Math.max(0, Math.floor(Number(seconds) || 0))
    var hours = Math.floor(total / 3600)
    var minutes = Math.floor((total % 3600) / 60)
    var secs = total % 60
    if (hours > 0) return hours + ":" + (minutes < 10 ? "0" : "") + minutes + ":" + (secs < 10 ? "0" : "") + secs
    return minutes + ":" + (secs < 10 ? "0" : "") + secs
  }

  // ---- cava -------------------------------------------------------------
  property bool cavaInstalled: false
  property bool cavaSeen: false
  property var bars: []
  readonly property int spectrumBars: 16
  readonly property string cavaConfigPath: Quickshell.env("HOME") + "/.config/omarchy/bar/cava.conf"
  readonly property bool cavaWanted: root.hasMedia

  function consumeCava(line) {
    var parts = String(line || "").split(";")
    var next = []
    for (var i = 0; i < parts.length && next.length < root.spectrumBars; i++) {
      var value = parseInt(parts[i], 10)
      if (value === value) next.push(Math.max(0, Math.min(100, value)))
    }
    if (next.length === 0) return
    root.cavaSeen = true
    root.bars = next
  }

  Process {
    id: cavaProbe
    command: ["bash", "-c", "command -v cava"]
    stdout: StdioCollector {
      onStreamFinished: root.cavaInstalled = String(text).trim() !== ""
    }
    Component.onCompleted: running = true
  }

  Process {
    id: cavaProc
    command: ["cava", "-p", root.cavaConfigPath]
    running: root.cavaInstalled && root.cavaWanted && (root.isPlaying || root.detailOpen)
    stdout: SplitParser {
      onRead: function(line) { root.consumeCava(line) }
    }
    onRunningChanged: if (!running) root.bars = []
  }

  // ---- bar row ----------------------------------------------------------
  Row {
    id: row
    anchors.centerIn: parent
    spacing: Style.space(6)

    Text {
      textFormat: Text.PlainText
      anchors.verticalCenter: parent.verticalCenter
      text: root.isPlaying ? "󰏤" : "󰐊"
      color: root.isPlaying ? root.barForeground : Qt.darker(root.barForeground, 1.5)
      font.family: root.fontFamily
      font.pixelSize: Style.font.body
      Behavior on color {
        enabled: !root.bar || root.bar.foregroundAnimationEnabled
        ColorAnimation { duration: Style.duration(160) }
      }
    }

    Item {
      id: scrollClip
      width: Math.min(root.maxLabelWidth, labelText.implicitWidth)
      height: labelText.implicitHeight
      clip: true
      anchors.verticalCenter: parent.verticalCenter
      visible: !root.vertical && root.title !== ""

      Text {
        id: labelText
        textFormat: Text.PlainText
        text: root.title + (root.title === "" && root.artist ? "  ·  " + root.artist : "")
        color: root.barForeground
        font.family: root.fontFamily
        font.pixelSize: Style.font.body
        anchors.verticalCenter: parent.verticalCenter

        property bool needsScroll: implicitWidth > scrollClip.width

        NumberAnimation on x {
          running: labelText.needsScroll && root.isPlaying && root.visible
            && !root.detailOpen && !root.vertical && !Style.reduceMotion
          onRunningChanged: if (!running) labelText.x = 0
          loops: Animation.Infinite
          duration: Style.duration(Math.max(6000, labelText.implicitWidth * 25))
          from: scrollClip.width
          to: -labelText.implicitWidth
          easing.type: Easing.Linear
        }
      }
    }

    // A small spectrum in the bar while the track plays.
    Row {
      id: spark
      visible: root.isPlaying && root.bars.length > 0 && !root.vertical
      spacing: 2
      height: Style.space(12)
      anchors.verticalCenter: parent.verticalCenter

      Repeater {
        model: 5

        Item {
          required property int index
          width: 2
          height: spark.height

          Rectangle {
            anchors.bottom: parent.bottom
            width: parent.width
            radius: width / 2
            color: root.barForeground
            opacity: 0.7
            height: {
              if (root.bars.length === 0) return 2
              var at = Math.min(root.bars.length - 1, Math.floor(index * root.bars.length / 5))
              return Math.max(2, (root.bars[at] || 0) / 100 * parent.height)
            }
            Behavior on height { NumberAnimation { duration: 90; easing.type: Easing.OutQuad } }
          }
        }
      }
    }
  }

  MouseArea {
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton

    onClicked: function(mouse) {
      if (!root.activePlayer) return
      if (mouse.button === Qt.MiddleButton) {
        if (root.activePlayer.canGoNext) root.activePlayer.next()
      } else if (mouse.button === Qt.RightButton) {
        root.activePlayer.togglePlaying()
      } else {
        root.detailOpen = !root.detailOpen
      }
    }
    onWheel: function(wheel) {
      if (!root.activePlayer) return
      if (wheel.angleDelta.y > 0 && root.activePlayer.canGoPrevious) root.activePlayer.previous()
      else if (wheel.angleDelta.y < 0 && root.activePlayer.canGoNext) root.activePlayer.next()
    }
    onEntered: if (root.bar) root.bar.showTooltip(root, root.title + (root.artist ? " — " + root.artist : ""))
    onExited: if (root.bar) root.bar.hideTooltip(root)
  }

  // ---- detail card ------------------------------------------------------
  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.detailOpen
    contentWidth: popup.fittedContentWidth(Style.space(360))
    contentHeight: popup.fittedContentHeight(column.implicitHeight)

    Column {
      id: column
      anchors.fill: parent
      spacing: Style.space(10)

      Row {
        spacing: Style.space(12)
        width: parent.width

        BorderSurface {
          width: Style.space(72)
          height: Style.space(72)
          radius: Style.spacing.labelGap
          color: Style.normalFillFor(root.bar.foreground, Commons.Color.accent)
          borderSpec: Border.controlSpec("normal", root.bar.foreground, Commons.Color.accent)

          SizedImage {
            anchors.fill: parent
            anchors.margins: Style.space(2)
            crop: true
            url: root.activePlayer && root.activePlayer.trackArtUrl ? root.activePlayer.trackArtUrl : ""
            visible: url != ""
          }

          Text {
            anchors.centerIn: parent
            visible: !root.activePlayer || !root.activePlayer.trackArtUrl
            text: "󰝚"
            color: root.bar.foreground
            font.family: root.bar.fontFamily
            font.pixelSize: Style.font.displayLarge
          }
        }

        Column {
          spacing: Style.space(3)
          width: parent.width - Style.space(84)
          anchors.verticalCenter: parent.verticalCenter

          Text {
            textFormat: Text.PlainText
            text: root.title || I18n.t("media.nothingPlaying")
            color: root.bar.foreground
            font.family: root.bar.fontFamily
            font.pixelSize: Style.font.subtitle
            font.bold: true
            elide: Text.ElideRight
            width: parent.width
          }

          Text {
            textFormat: Text.PlainText
            text: root.artist
            color: Qt.darker(root.bar.foreground, 1.3)
            font.family: root.bar.fontFamily
            font.pixelSize: Style.font.body
            elide: Text.ElideRight
            width: parent.width
            visible: text !== ""
          }

          Text {
            textFormat: Text.PlainText
            text: root.album
            color: Qt.darker(root.bar.foreground, 1.6)
            font.family: root.bar.fontFamily
            font.pixelSize: Style.font.caption
            elide: Text.ElideRight
            width: parent.width
            visible: text !== ""
          }

          Text {
            textFormat: Text.PlainText
            text: root.identity
            color: Qt.darker(root.bar.foreground, 1.8)
            font.family: root.bar.fontFamily
            font.pixelSize: Style.font.caption
            elide: Text.ElideRight
            width: parent.width
            visible: text !== "" && text !== root.artist
          }
        }
      }

      // Progress and seeking, only when the player reports a length.
      Item {
        width: parent.width
        height: root.length > 0 ? progressColumn.implicitHeight : 0
        visible: root.length > 0

        Column {
          id: progressColumn
          width: parent.width
          spacing: Style.space(4)

          Item {
            id: progressTrack
            width: parent.width
            height: Style.space(14)

            Rectangle {
              anchors.verticalCenter: parent.verticalCenter
              width: parent.width
              height: Style.space(3)
              radius: height / 2
              color: Util.alpha(root.bar.foreground, 0.16)
            }

            Rectangle {
              anchors.verticalCenter: parent.verticalCenter
              width: parent.width * root.progress
              height: Style.space(3)
              radius: height / 2
              color: root.bar.foreground
              opacity: 0.85
            }

            MouseArea {
              anchors.fill: parent
              enabled: root.canSeek
              cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
              function seekAt(x) {
                if (!root.activePlayer || !root.canSeek || root.length <= 0) return
                var ratio = Math.max(0, Math.min(1, x / width))
                root.activePlayer.position = ratio * root.length
              }
              onClicked: function(mouse) { seekAt(mouse.x) }
              onPositionChanged: function(mouse) { if (pressed) seekAt(mouse.x) }
            }
          }

          Item {
            width: parent.width
            height: timeRow.implicitHeight

            Row {
              id: timeRow
              anchors.left: parent.left
              spacing: Style.space(2)
              Text {
                textFormat: Text.PlainText
                text: root.timeText(root.position)
                color: Qt.darker(root.bar.foreground, 1.4)
                font.family: root.bar.fontFamily
                font.pixelSize: Style.font.caption
              }
            }

            Text {
              textFormat: Text.PlainText
              anchors.right: parent.right
              text: root.timeText(root.length)
              color: Qt.darker(root.bar.foreground, 1.4)
              font.family: root.bar.fontFamily
              font.pixelSize: Style.font.caption
            }
          }
        }
      }

      Row {
        anchors.horizontalCenter: parent.horizontalCenter
        spacing: Style.space(6)
        LayoutMirroring.enabled: false
        LayoutMirroring.childrenInherit: true

        Button {
          iconText: "󰒮"
          foreground: root.bar.foreground
          horizontalPadding: Style.spacing.controlPaddingX
          verticalPadding: Style.spacing.controlPaddingY
          enabled: root.activePlayer && root.activePlayer.canGoPrevious
          opacity: enabled ? 1.0 : 0.4
          onClicked: if (root.activePlayer) root.activePlayer.previous()
        }

        Button {
          iconText: root.isPlaying ? "󰏤" : "󰐊"
          foreground: root.bar.foreground
          horizontalPadding: Style.spacing.panelGap
          verticalPadding: Style.spacing.controlPaddingY
          iconSize: Style.font.iconLarge
          enabled: root.activePlayer && (root.activePlayer.canTogglePlaying || root.activePlayer.canPlay || root.activePlayer.canPause)
          opacity: enabled ? 1.0 : 0.4
          onClicked: if (root.activePlayer) root.activePlayer.togglePlaying()
        }

        Button {
          iconText: "󰒭"
          foreground: root.bar.foreground
          horizontalPadding: Style.spacing.controlPaddingX
          verticalPadding: Style.spacing.controlPaddingY
          enabled: root.activePlayer && root.activePlayer.canGoNext
          opacity: enabled ? 1.0 : 0.4
          onClicked: if (root.activePlayer) root.activePlayer.next()
        }
      }

      // The cava spectrum, drawn from the same frames the bar spark reads.
      BorderSurface {
        width: parent.width
        height: Style.space(64)
        radius: Style.spacing.labelGap
        color: Util.alpha(root.bar.foreground, 0.05)
        borderSpec: Border.none()
        visible: root.cavaInstalled

        Item {
          id: spectrum
          anchors.fill: parent
          anchors.margins: Style.space(8)

          Row {
            id: spectrumRow
            anchors.fill: parent
            spacing: 2

            Repeater {
              model: root.spectrumBars

              Item {
                required property int index
                width: (spectrumRow.width - spectrumRow.spacing * (root.spectrumBars - 1)) / root.spectrumBars
                height: spectrumRow.height

                Rectangle {
                  anchors.bottom: parent.bottom
                  anchors.horizontalCenter: parent.horizontalCenter
                  width: parent.width
                  radius: width / 2
                  color: root.bar.foreground
                  opacity: 0.8
                  height: {
                    var value = index < root.bars.length ? root.bars[index] : 0
                    return Math.max(2, value / 100 * parent.height)
                  }
                  Behavior on height { NumberAnimation { duration: 90; easing.type: Easing.OutQuad } }
                }
              }
            }
          }
        }
      }

      PanelSeparator {
        visible: root.sourcePlayers.length > 1
        foreground: root.bar.foreground
      }

      Column {
        id: sourceList
        visible: root.sourcePlayers.length > 1
        width: parent.width
        spacing: Style.space(4)

        Repeater {
          model: root.sourcePlayers

          BorderSurface {
            id: sourceRow
            required property var modelData

            readonly property var player: modelData
            readonly property bool selected: root.playerKey(player) === root.playerKey(root.activePlayer)
            readonly property string sourceTitle: player ? (player.trackTitle || player.identity || player.desktopEntry || I18n.t("media.mediaSource")) : I18n.t("media.mediaSource")
            readonly property string sourceDetail: player && player.trackArtist ? player.trackArtist : (player && player.identity ? player.identity : "")

            width: sourceList.width
            height: sourceInner.implicitHeight + Style.space(10)
            radius: Style.spacing.labelGap
            color: selected ? Style.selectedFillFor(root.bar.foreground, Commons.Color.accent) : "transparent"
            borderSpec: selected ? Border.controlSpec("normal", root.bar.foreground, Commons.Color.accent) : Border.none()

            Row {
              id: sourceInner
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              anchors.leftMargin: sourceRow.borderLeft + Style.space(8)
              anchors.rightMargin: sourceRow.borderRight + Style.space(8)
              spacing: Style.space(8)

              Text {
                textFormat: Text.PlainText
                text: sourceRow.player && sourceRow.player.isPlaying ? "󰏤" : "󰐊"
                color: root.bar.foreground
                font.family: root.bar.fontFamily
                font.pixelSize: Style.font.body
                width: Style.space(18)
                horizontalAlignment: Text.AlignHCenter
                anchors.verticalCenter: parent.verticalCenter
              }

              Column {
                width: parent.width - Style.space(26)
                spacing: Style.space(1)
                anchors.verticalCenter: parent.verticalCenter

                Text {
                  textFormat: Text.PlainText
                  text: sourceRow.sourceTitle
                  color: root.bar.foreground
                  font.family: root.bar.fontFamily
                  font.pixelSize: Style.font.bodySmall
                  font.bold: sourceRow.selected
                  elide: Text.ElideRight
                  width: parent.width
                }

                Text {
                  textFormat: Text.PlainText
                  text: sourceRow.sourceDetail
                  color: Qt.darker(root.bar.foreground, 1.5)
                  font.family: root.bar.fontFamily
                  font.pixelSize: Style.font.caption
                  elide: Text.ElideRight
                  width: parent.width
                  visible: text !== ""
                }
              }
            }

            MouseArea {
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: root.preferredKey = root.playerKey(sourceRow.player)
            }
          }
        }
      }
    }
  }
}
