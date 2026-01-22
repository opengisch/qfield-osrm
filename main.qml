import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtCore
import QtQuick.Shapes
import org.qfield
import org.qgis
import Theme

import "qrc:/qml" as QFieldItems

Item {
  id: plugin

  property var mainWindow: iface.mainWindow()
  property var mapCanvas: iface.mapCanvas()
  property var canvasMenu: iface.findItemByObjectName('canvasMenu')

  readonly property var presets: [
    { name: "OSRM Car", url: "https://routing.openstreetmap.de/routed-car/route/v1/driving" },
    { name: "OSRM Bike", url: "https://routing.openstreetmap.de/routed-bike/route/v1/cycling" },
    { name: "OSRM Foot", url: "https://routing.openstreetmap.de/routed-foot/route/v1/walking" }
  ]

  function getPresetByName(name) {
    return presets.find(p => p.name === name);
  }

  function getActivePreset() {
    return getPresetByName(settings.service_endpoint) || presets[0];
  }

  Component.onCompleted: {
    iface.addItemToCanvasActionsToolbar(pluginButtonsContainer)
  }

  Settings {
    id: settings
    category: "qfield-osrm-plugin"

    property string service_endpoint: "OSRM Car"
    property string service_custom_url: ""
    property string service_custom_url_history: "[]"
  }

  function configure() {
    settingsDialog.open();
  }

  Marker {
    id: startMarker
    parent: mapCanvas
    visible: routeStartPoint != undefined

    sourcePosition: routeStartPoint ? routeStartPoint : GeometryUtils.emptyPoint()
    sourceCrs: routeRenderer.geometryWrapper.crs
    destinationCrs: mapCanvas.mapSettings.destinationCrs
    fillColor: "green"
  }

  Marker {
    id: midMarker
    parent: mapCanvas
    visible: routeMidPoint != undefined

    sourcePosition: routeMidPoint ? routeMidPoint : GeometryUtils.emptyPoint()
    sourceCrs: routeRenderer.geometryWrapper.crs
    destinationCrs: mapCanvas.mapSettings.destinationCrs
    fillColor: "gold"
  }

  Marker {
    id: endMarker
    parent: mapCanvas
    visible: routeEndPoint != undefined

    sourcePosition: routeEndPoint ? routeEndPoint : GeometryUtils.emptyPoint()
    sourceCrs: routeRenderer.geometryWrapper.crs
    destinationCrs: mapCanvas.mapSettings.destinationCrs
    fillColor: "orangered"
  }

  QFieldItems.GeometryRenderer {
    id: routeRenderer
    parent: mapCanvas
    mapSettings: mapCanvas.mapSettings
    geometryWrapper.crs: CoordinateReferenceSystemUtils.wgs84Crs()
    lineWidth: 6
    color: "#99562b7a"
  }

  Rectangle {
    id: pluginButtonsContainer
    width: childrenRect.width + 10
    height: 48
    radius: height / 2
    gradient: Gradient {
      orientation: Gradient.Horizontal
      GradientStop { position: 0.0; color: "#015491" }
      GradientStop { position: 1.0; color: "#562b7a" }
    }

    QfToolButton {
      id: addStartPointButton
      anchors.left: parent.left
      anchors.leftMargin: 5
      anchors.verticalCenter: parent.verticalCenter
      width: parent.height - 10
      height: width
      iconSource: 'routeStartIcon.svg'
      iconColor: "white"
      bgcolor: routeStartPoint != undefined ? "green" : "transparent"
      round: true

      onClicked: {
        routeStartPoint = GeometryUtils.reprojectPointToWgs84(canvasMenu.point, mapCanvas.mapSettings.destinationCrs)
        if (routeEndPoint != undefined) {
          getRoute()
        }
        canvasMenu.close()
      }
    }

    QfToolButton {
      id: addMidPointButton
      anchors.left: addStartPointButton.right
      anchors.leftMargin: 5
      anchors.verticalCenter: parent.verticalCenter
      width: parent.height - 10
      height: width
      iconSource: 'routeMidIcon.svg'
      iconColor: "white"
      bgcolor: routeMidPoint != undefined ? "gold" : "transparent"
      round: true

      onClicked: {
        routeMidPoint = GeometryUtils.reprojectPointToWgs84(canvasMenu.point, mapCanvas.mapSettings.destinationCrs)
        if (routeMidPoint != undefined && routeEndPoint != undefined) {
          getRoute()
        }
        canvasMenu.close()
      }
    }

    QfToolButton {
      id: addEndPointButton
      anchors.left: addMidPointButton.right
      anchors.leftMargin: 5
      anchors.verticalCenter: parent.verticalCenter
      width: parent.height - 10
      height: width
      iconSource: 'routeEndIcon.svg'
      iconColor: "white"
      bgcolor: routeEndPoint != undefined ? "orangered" : "transparent"
      round: true

      onClicked: {
        routeEndPoint = GeometryUtils.reprojectPointToWgs84(canvasMenu.point, mapCanvas.mapSettings.destinationCrs)
        if (routeStartPoint != undefined) {
          getRoute()
        }
        canvasMenu.close()
      }
    }

    QfToolButton {
      id: clearPointsButton
      anchors.left: addEndPointButton.right
      anchors.leftMargin: 5
      anchors.verticalCenter: parent.verticalCenter
      width: parent.height - 10
      height: width
      iconSource: 'routeClearIcon.svg'
      iconColor: "white"
      round: true
      enabled: routeStartPoint != undefined || routeEndPoint != undefined
      opacity: enabled ? 1.0 : 0.5

      onClicked: {
        routeStartPoint = undefined
        routeMidPoint = undefined
        routeEndPoint = undefined
        routeRenderer.geometryWrapper.qgsGeometry = GeometryUtils.createGeometryFromWkt("")
        canvasMenu.close()
      }
    }
  }

  property var routeStartPoint: undefined
  property var routeMidPoint: undefined
  property var routeEndPoint: undefined
  property var routeRequest: undefined
  property var routeJson: undefined

  function getRoute() {
    routeRequest = new XMLHttpRequest()
    routeRequest.onreadystatechange = () => {
      if (routeRequest.readyState === XMLHttpRequest.DONE) {
        routeJson = JSON.parse(routeRequest.response)
        processRoute()
      }
    }
    const startBlock = routeStartPoint.x+","+routeStartPoint.y+";"
    const midBlock = routeMidPoint != undefined ? routeMidPoint.x+","+routeMidPoint.y+";" : ""
    const endBlock = routeEndPoint.x+","+routeEndPoint.y

    const baseUrl = settings.service_custom_url || getActivePreset().url
    const url = baseUrl + "/" + startBlock + midBlock + endBlock + "?overview=false&geometries=geojson&steps=true"
    console.log(url)

    routeRequest.open("GET", url)
    routeRequest.send()
  }

  function processRoute() {
    if (routeJson !== undefined && routeJson['routes'] && routeJson['routes'].length > 0) {
      let points = []
      for (let leg of routeJson['routes'][0]['legs']) {
        for (let step of leg['steps']) {
          for (let coordinates of step['geometry']['coordinates']) {
            points.push(coordinates[0] + ' ' + coordinates[1])
          }
        }
      }
      const wkt = "LINESTRING(" + points.join(",") + ")"
      routeRenderer.geometryWrapper.qgsGeometry = GeometryUtils.createGeometryFromWkt(wkt)
    }
  }

  Dialog {
    id: settingsDialog
    parent: mainWindow.contentItem
    visible: false
    modal: true
    font: Theme.defaultFont
    standardButtons: Dialog.Ok | Dialog.Cancel
    title: qsTr("OSRM Routing Settings")
    x: (mainWindow.width - width) / 2
    y: (mainWindow.height - height) / 2
    width: mainWindow.width * 0.8

    property var urlHistory: []

    function loadHistory() {
      try {
        urlHistory = JSON.parse(settings.service_custom_url_history);
        if (!Array.isArray(urlHistory)) urlHistory = [];
      } catch (e) {
        urlHistory = [];
      }
    }

    function saveToHistory(url) {
      urlHistory = urlHistory.filter(e => e !== url);
      urlHistory.unshift(url);
      if (urlHistory.length > 10) urlHistory.length = 10;
      settings.service_custom_url_history = JSON.stringify(urlHistory);
    }

    function deleteFromHistory() {
      const url = customUrlCombo.editText.trim();
      urlHistory = urlHistory.filter(e => e !== url);
      settings.service_custom_url_history = JSON.stringify(urlHistory);
      updateCustomUrlCombo();
    }

    function updateCustomUrlCombo() {
      customUrlCombo.model = urlHistory;
    }

    function updateUI() {
      const isCustom = endpointCombo.currentText === qsTr("Custom");
      customUrlRow.visible = isCustom;

      if (isCustom) {
        updateCustomUrlCombo();
        Qt.callLater(() => {
          customUrlCombo.forceActiveFocus();
          Qt.inputMethod.show();
        });
      }
    }

    onOpened: {
      loadHistory();

      let endpointItems = presets.map(p => p.name);
      endpointItems.push(qsTr("Custom"));
      endpointCombo.model = endpointItems;

      const isCustom = settings.service_custom_url !== "";
      if (isCustom) {
        endpointCombo.currentIndex = endpointCombo.model.length - 1;
        customUrlCombo.editText = settings.service_custom_url;
      } else {
        const idx = endpointCombo.model.indexOf(settings.service_endpoint);
        endpointCombo.currentIndex = idx !== -1 ? idx : 0;
      }

      updateUI();
    }

    ColumnLayout {
      width: parent.width
      spacing: 10

      Label {
        text: qsTr("Service URL")
        font: Theme.defaultFont
      }

      ComboBox {
        id: endpointCombo
        Layout.fillWidth: true
        font: Theme.defaultFont
        onActivated: settingsDialog.updateUI()
      }

      RowLayout {
        id: customUrlRow
        Layout.fillWidth: true
        spacing: 8
        visible: false

        ComboBox {
          id: customUrlCombo
          Layout.fillWidth: true
          font: Theme.defaultFont
          editable: true
        }

        QfToolButton {
          bgcolor: "transparent"
          iconSource: Theme.getThemeVectorIcon("ic_delete_forever_white_24dp")
          iconColor: Theme.mainTextColor
          onClicked: {
            settingsDialog.deleteFromHistory();
            mainWindow.displayToast(qsTr("Removed URL"));
          }
        }
      }

      Label {
        Layout.fillWidth: true
        Layout.topMargin: 10
        Layout.bottomMargin: 10
        font: Theme.defaultFont
        color: Theme.secondaryTextColor
        wrapMode: Text.WordWrap
        text: qsTr("OSRM is an open source routing engine for shortest paths in road networks. To know more about it, <a href=\"https://project-osrm.org/\">visit its website</a>.")

        onLinkActivated: link => { Qt.openUrlExternally(link); }
      }
    }

    onAccepted: {
      const isCustom = endpointCombo.currentText === qsTr("Custom");

      if (isCustom) {
        const url = customUrlCombo.editText.trim();
        if (!url) {
          mainWindow.displayToast(qsTr("URL is required"));
          return;
        }
        if (!url.startsWith("http://") && !url.startsWith("https://")) {
          mainWindow.displayToast(qsTr("Invalid URL entered"));
          return;
        }

        settings.service_endpoint = "Custom";
        settings.service_custom_url = url;
        saveToHistory(url);
      } else {
        settings.service_endpoint = endpointCombo.currentText;
        settings.service_custom_url = "";
      }

      mainWindow.displayToast(qsTr("Settings stored"));
    }
  }
}
