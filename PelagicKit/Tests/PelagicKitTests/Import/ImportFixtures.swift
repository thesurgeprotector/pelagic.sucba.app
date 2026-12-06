import Foundation

/// Small synthetic files shaped like real exports. Names and places are
/// placeholders.
enum ImportFixtures {
    /// Shaped like MacDive's UDDF 3.2 export (namespaced root, SI units,
    /// computer linked under informationafterdive/equipmentused).
    static let uddf = """
    <?xml version="1.0" encoding="UTF-8" ?>
    <uddf xmlns="http://www.streit.cc/uddf/3.2/" version="3.2.1">
      <generator><name>MacDive</name></generator>
      <diver>
        <owner id="owner"><personal><firstname>Sample</firstname></personal>
          <equipment>
            <divecomputer id="dc1"><name>Shearwater Peregrine</name><manufacturer id="m"><name>Shearwater</name></manufacturer><model>Peregrine</model><serialnumber>ABC123</serialnumber></divecomputer>
          </equipment>
        </owner>
        <buddy id="b1"><personal><firstname>Alex</firstname><lastname>Sample</lastname></personal></buddy>
      </diver>
      <divesite>
        <site id="s1"><name>Sample Reef (placeholder)</name>
          <geography><address><country>Placeholderland</country></address><location>Sample Bay</location><latitude>10.5</latitude><longitude>-20.25</longitude></geography>
        </site>
      </divesite>
      <gasdefinitions>
        <mix id="ean32"><name>EAN32</name><o2>0.32</o2><n2>0.68</n2><he>0.00</he></mix>
        <mix id="air"><name>Air</name><o2>0.21</o2><n2>0.79</n2><he>0.00</he></mix>
      </gasdefinitions>
      <profiledata>
        <repetitiongroup id="rg1">
          <dive id="d1">
            <informationbeforedive>
              <link ref="s1" /><link ref="b1" />
              <surfaceintervalbeforedive><infinity /></surfaceintervalbeforedive>
              <datetime>2023-11-21T10:50:00</datetime>
              <divenumber>1</divenumber>
            </informationbeforedive>
            <informationafterdive>
              <greatestdepth>11.28</greatestdepth>
              <diveduration>2220.00</diveduration>
              <lowesttemperature>300.93</lowesttemperature>
            </informationafterdive>
          </dive>
        </repetitiongroup>
        <repetitiongroup id="rg2">
          <dive id="d2">
            <informationbeforedive>
              <link ref="s1" />
              <surfaceintervalbeforedive><passedtime>3600</passedtime></surfaceintervalbeforedive>
              <datetime>2025-05-24T08:55:13</datetime>
              <divenumber>8</divenumber>
            </informationbeforedive>
            <informationafterdive>
              <greatestdepth>16.79</greatestdepth>
              <diveduration>2140.00</diveduration>
              <lowesttemperature>289.26</lowesttemperature>
              <notes><para><![CDATA[Rash guard, no wetsuit]]></para></notes>
              <equipmentused><link ref="dc1" /></equipmentused>
            </informationafterdive>
            <tankdata>
              <link ref="air" />
              <tankvolume>0.0111</tankvolume>
              <tankpressurebegin>19415636.53</tankpressurebegin>
              <tankpressureend>5226226.03</tankpressureend>
            </tankdata>
            <samples>
              <waypoint><depth>0.0</depth><divetime>0.0</divetime><switchmix ref="air" /></waypoint>
              <waypoint><depth>10.0</depth><divetime>60</divetime><temperature>292.15</temperature><tankpressure>19000000</tankpressure></waypoint>
              <waypoint><depth>16.79</depth><divetime>600</divetime><temperature>289.26</temperature><tankpressure>12000000</tankpressure></waypoint>
              <waypoint><depth>0.5</depth><divetime>2140</divetime><temperature>290.15</temperature><tankpressure>5226226</tankpressure></waypoint>
            </samples>
          </dive>
        </repetitiongroup>
      </profiledata>
    </uddf>
    """

    /// Shaped like Shearwater Cloud's UDDF export: one slot per tank the
    /// computer can track (most empty), samples pointing at tanks as "T1",
    /// "T3"…, about 562 bar for unpaired transmitters, and an empty notes
    /// template. Values are made up.
    static let shearwaterUDDF = """
    <?xml version="1.0" encoding="utf-8"?>
    <uddf version="3.2.3" xmlns="http://www.streit.cc/uddf/3.2/">
      <generator><name>Shearwater Cloud Desktop</name></generator>
      <gasdefinitions>
        <mix id="OC1:21/00"><name>OC1</name><o2>0.21</o2><he>0</he></mix>
      </gasdefinitions>
      <profiledata><repetitiongroup>
        <dive id="1">
          <informationbeforedive><divenumber>16</divenumber><datetime>2025-05-25T11:20:00Z</datetime></informationbeforedive>
          <tankdata><tankpressurebegin>20000000</tankpressurebegin><tankpressureend>10000000</tankpressureend></tankdata>
          <tankdata><tankpressurebegin>0</tankpressurebegin><tankpressureend>0</tankpressureend></tankdata>
          <tankdata><tankpressurebegin>0</tankpressurebegin><tankpressureend>0</tankpressureend></tankdata>
          <tankdata><tankpressurebegin>0</tankpressurebegin><tankpressureend>0</tankpressureend></tankdata>
          <samples>
            <waypoint><calculatedpo2>0.29</calculatedpo2><depth>3</depth><divetime>0</divetime><switchmix ref="OC1:21/00" /><tankpressure ref="T3">56247452</tankpressure><tankpressure ref="T4">56247452</tankpressure><temperature>295.15</temperature></waypoint>
            <waypoint><calculatedpo2>0.4</calculatedpo2><depth>10</depth><divetime>60</divetime><tankpressure ref="T1">19000000</tankpressure><tankpressure ref="T3">56247452</tankpressure><temperature>294.15</temperature><nodecotime>5940</nodecotime><heartrate>92</heartrate></waypoint>
            <waypoint><calculatedpo2>0.5</calculatedpo2><depth>14</depth><divetime>120</divetime><tankpressure ref="T1">17000000</tankpressure><temperature>293.15</temperature><nodecotime>0</nodecotime><decostop kind="mandatory" decodepth="3" duration="120" /></waypoint>
            <waypoint><depth>0</depth><divetime>180</divetime><tankpressure ref="T1">10000000</tankpressure><temperature>293.15</temperature></waypoint>
          </samples>
          <informationafterdive>
            <greatestdepth>14</greatestdepth>
            <notes>
              <para>Summary:  
    </para>
              <para>Environment:  
    </para>
              <para>Gear:  
    </para>
            </notes>
            <diveduration>180</diveduration>
          </informationafterdive>
        </dive>
      </repetitiongroup></profiledata>
    </uddf>
    """

    static let subsurface = """
    <divelog program='subsurface' version='3'>
    <divesites>
    <site uuid='4a1' name='Sample Wreck (placeholder)' gps='32.780110 -117.285420'>
      <geo cat='2' origin='0' value='Sample Country'/>
    </site>
    </divesites>
    <dives>
    <trip date='2024-06-02' time='07:00:00' location='Sample trip'>
    <dive number='7' rating='4' tags='boat, wreck' divesiteid='4a1' date='2024-06-02' time='07:15:00' duration='28:00 min'>
      <buddy>Alex, Jo</buddy>
      <divemaster>Sam</divemaster>
      <notes>Placeholder notes</notes>
      <cylinder size='11.1 l' workpressure='207.0 bar' description='AL80' o2='32.0%' start='200.0 bar' end='70.0 bar' />
      <weightsystem weight='4.0 kg' description='belt' />
      <divecomputer model='Shearwater Peregrine' deviceid='abcd' diveid='feed01'>
      <depth max='11.28 m' mean='7.1 m' />
      <temperature water='18.0 C' air='22.0 C' />
      <water salinity='1030 g/l' />
      <sample time='0:10 min' depth='1.2 m' temp='19.0 C' pressure='200.0 bar' />
      <sample time='5:00 min' depth='11.28 m' />
      <sample time='27:50 min' depth='0.5 m' pressure='70.0 bar' />
      </divecomputer>
    </dive>
    </trip>
    </dives>
    </divelog>
    """

    static let macDiveXML = """
    <?xml version="1.0" encoding="UTF-8"?>
    <dives>
      <units>Imperial</units>
      <schema>2.2.0</schema>
      <dive>
        <date>2024-01-12 09:16:00</date>
        <identifier>md-5</identifier>
        <diveNumber>5</diveNumber>
        <rating>3</rating>
        <computer>Shearwater Peregrine</computer>
        <serial>ABC123</serial>
        <maxDepth>20</maxDepth>
        <averageDepth>12</averageDepth>
        <duration>3180</duration>
        <tempAir>80</tempAir>
        <tempLow>77</tempLow>
        <visibility>50</visibility>
        <weight>10</weight>
        <notes>Placeholder</notes>
        <diveMaster>Sam</diveMaster>
        <diveOperator>Sample Shop</diveOperator>
        <site>
          <country>Placeholderland</country>
          <location>Sample Bay</location>
          <name>Sample Reef (placeholder)</name>
          <lat>7.13404</lat>
          <lon>134.22065</lon>
          <waterType>Salt</waterType>
        </site>
        <tags><tag>sample</tag></tags>
        <types><type>Boat</type><type>Drift</type></types>
        <buddies><buddy>Alex</buddy></buddies>
        <gases>
          <gas>
            <pressureStart>3000</pressureStart>
            <pressureEnd>1000</pressureEnd>
            <oxygen>32</oxygen>
            <helium>0</helium>
            <double>0</double>
            <tankSize>80</tankSize>
            <workingPressure>3000</workingPressure>
            <tankName>Aluminum 80</tankName>
          </gas>
        </gases>
        <samples>
          <sample><time>0</time><depth>0</depth><pressure>3000</pressure><temperature>80</temperature></sample>
          <sample><time>60</time><depth>20</depth><pressure>2900</pressure><temperature>77</temperature></sample>
        </samples>
      </dive>
    </dives>
    """

    static let csv = """
    Dive #,Date,Time,Site,Country,Max Depth (ft),Duration,Water Temp (°F),Start Pressure (psi),End Pressure (psi),O2 %,Buddy,Notes
    12,2024-03-02,09:30,Sample Reef (placeholder),Placeholderland,60,45,79,3000,800,32,"Alex, Jo","Turtle, ""big"" one"
    13,2024-03-02,13:05,Sample Wall (placeholder),Placeholderland,40,0:52,80,3000,1000,21,,
    ,not a date,,,,,,,,,,,
    """

    /// A minimal Garmin FIT dive: file_id, session, dive_summary, dive_gas
    /// and three depth records (the last with a compressed timestamp).
    static var fit: Data {
        var w = FITWriter()
        // file_id: manufacturer(1)=garmin, product(2), serial(3)
        w.define(local: 0, global: 0, fields: [(1, 2, 0x84), (2, 2, 0x84), (3, 4, 0x8C)])
        w.data(local: 0, values: [.u16(1), .u16(2859), .u32(3_456_789)])
        // session: start_time(2), total_elapsed_time(7) ms, start lat(3)/long(4)
        w.define(local: 1, global: 18, fields: [(2, 4, 0x86), (7, 4, 0x86), (3, 4, 0x85), (4, 4, 0x85)])
        w.data(local: 1, values: [.u32(1_000_000_000), .u32(2_400_000), .s32(119_304_647), .s32(-238_609_294)])
        // dive_summary: reference_mesg(0)=18, avg(2), max(3) mm, dive_number(10), bottom_time(11) ms
        w.define(local: 2, global: 268, fields: [(0, 2, 0x84), (2, 4, 0x86), (3, 4, 0x86), (10, 4, 0x86), (11, 4, 0x86)])
        w.data(local: 2, values: [.u16(18), .u32(9_500), .u32(18_250), .u32(42), .u32(2_000_000)])
        // dive_gas: helium(0), oxygen(1), status(2)=enabled
        w.define(local: 3, global: 259, fields: [(0, 1, 0x02), (1, 1, 0x02), (2, 1, 0x00)])
        w.data(local: 3, values: [.u8(0), .u8(32), .u8(1)])
        // record: timestamp(253), depth(92) mm, temperature(13) C
        w.define(local: 4, global: 20, fields: [(253, 4, 0x86), (92, 4, 0x86), (13, 1, 0x01)])
        w.data(local: 4, values: [.u32(1_000_000_000), .u32(0), .s8(24)])
        w.data(local: 4, values: [.u32(1_000_000_010), .u32(18_250), .s8(22)])
        // Compressed timestamp record: local 4 can't be used (2 bits), so
        // define local 1 again as a record without timestamp.
        w.define(local: 1, global: 20, fields: [(92, 4, 0x86), (13, 1, 0x01)])
        w.compressed(local: 1, offset: (1_000_000_020 & 0x1F), values: [.u32(1_000), .s8(23)])
        return w.finish()
    }
}

/// Writes little-endian FIT files for tests.
struct FITWriter {
    enum Value { case u8(UInt8), s8(Int8), u16(UInt16), u32(UInt32), s32(Int32) }
    private var body: [UInt8] = []

    mutating func define(local: UInt8, global: UInt16, fields: [(UInt8, UInt8, UInt8)]) {
        body.append(0x40 | local)
        body += [0, 0, UInt8(global & 0xFF), UInt8(global >> 8), UInt8(fields.count)]
        for (number, size, type) in fields { body += [number, size, type] }
    }

    mutating func data(local: UInt8, values: [Value]) {
        body.append(local)
        append(values)
    }

    mutating func compressed(local: UInt8, offset: UInt32, values: [Value]) {
        body.append(0x80 | (local << 5) | UInt8(offset & 0x1F))
        append(values)
    }

    private mutating func append(_ values: [Value]) {
        for value in values {
            switch value {
            case .u8(let v): body.append(v)
            case .s8(let v): body.append(UInt8(bitPattern: v))
            case .u16(let v): body += [UInt8(v & 0xFF), UInt8(v >> 8)]
            case .u32(let v): body += (0..<4).map { UInt8((v >> ($0 * 8)) & 0xFF) }
            case .s32(let v): body += (0..<4).map { UInt8((UInt32(bitPattern: v) >> ($0 * 8)) & 0xFF) }
            }
        }
    }

    func finish() -> Data {
        let size = UInt32(body.count)
        var header: [UInt8] = [14, 0x20, 0x08, 0x08]
        header += (0..<4).map { UInt8((size >> ($0 * 8)) & 0xFF) }
        header += Array(".FIT".utf8) + [0, 0]
        return Data(header + body + [0, 0]) // CRC not checked
    }
}
