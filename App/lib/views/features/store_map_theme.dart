import 'package:vector_tile_renderer/vector_tile_renderer.dart' as renderer;

const _major = ['motorway', 'trunk', 'primary', 'secondary'];
const _local = ['tertiary', 'minor', 'service', 'track'];

renderer.Theme storeMapTheme() => renderer.ThemeReader().read({
  'id': 'agrhi-streets',
  'metadata': {'version': '1'},
  'layers': [
    {
      'id': 'land',
      'type': 'background',
      'paint': {'background-color': '#F1F3F4'},
    },
    for (final layer in ['landcover', 'landuse', 'park', 'water', 'building'])
      {
        'id': layer,
        'type': 'fill',
        'source': 'openmaptiles',
        'source-layer': layer,
        if (layer == 'building') 'minzoom': 16,
        if (layer == 'landcover' || layer == 'landuse')
          'filter': [
            'in',
            'class',
            'wood',
            'grass',
            'farmland',
            'forest',
            'meadow',
            'park',
          ],
        'paint': {
          'fill-color': switch (layer) {
            'water' => '#A8D8F8',
            'building' => '#E3E6E8',
            'park' => '#BDE9C9',
            _ => '#D5EFDA',
          },
        },
      },
    {
      'id': 'streams',
      'type': 'line',
      'source': 'openmaptiles',
      'source-layer': 'waterway',
      'paint': {'line-color': '#A8D8F8', 'line-width': 2},
    },
    for (final major in [false, true])
      for (final edge in [true, false])
        {
          'id': '${major ? "main" : "local"}-${edge ? "edge" : "road"}',
          'type': 'line',
          'source': 'openmaptiles',
          'source-layer': 'transportation',
          'minzoom': major ? 5 : 12,
          'filter': ['in', 'class', ...(major ? _major : _local)],
          'layout': {'line-cap': 'round', 'line-join': 'round'},
          'paint': {
            'line-color': edge ? '#D3D9DD' : (major ? '#FFE29A' : '#FFFFFF'),
            'line-width': {
              'stops': [
                [6, edge ? 1.2 : 0.8],
                [12, (major ? 3 : 1) + (edge ? 1 : 0)],
                [16, (major ? 11 : 6) + (edge ? 1.5 : 0)],
                [19, (major ? 36 : 20) + (edge ? 2 : 0)],
              ],
            },
          },
        },
    // Only named roads get text. Store pins are rendered by the app.
    for (final major in [true, false])
      {
        'id': major ? 'main-road-names' : 'local-road-names',
        'type': 'symbol',
        'source': 'openmaptiles',
        'source-layer': 'transportation_name',
        'minzoom': major ? 12 : 16,
        'filter': [
          'in',
          'class',
          ...(major ? _major : ['tertiary', 'minor']),
        ],
        'layout': {
          'symbol-placement': 'line',
          'text-font': ['Roboto'],
          'text-field': '{name}',
          'text-size': major ? 12 : 11,
        },
        'paint': {
          'text-color': '#475461',
          'text-halo-color': '#FFFFFF',
          'text-halo-width': 1.5,
        },
      },
  ],
});
