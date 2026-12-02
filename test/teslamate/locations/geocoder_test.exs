defmodule TeslaMate.Locations.GeocoderTest do
  use ExUnit.Case, async: false

  alias TeslaMate.Locations.Geocoder

  import Mock

  defp geocoder_mock(lat, lon, body) do
    {Tesla.Adapter.Finch, [],
     call: fn %Tesla.Env{} = env, _opts ->
       assert env.url == "https://nominatim-osm.mytesla.cc/reverse"

       assert env.query == [
                {:format, :jsonv2},
                {:addressdetails, 1},
                {:extratags, 1},
                {:namedetails, 1},
                {:zoom, 19},
                {:lat, lat},
                {:lon, lon}
              ]

       env = %Tesla.Env{
         body: body,
         headers: [
           {"date", "Sun, 01 Sep 2019 21:03:23 GMT"},
           {"server", "Apache/2.4.29 (Ubuntu)"},
           {"access-control-allow-origin", "*"},
           {"access-control-allow-methods", "OPTIONS,GET"},
           {"strict-transport-security", "max-age=31536000; includeSubDomains; preload"},
           {"expect-ct",
            "max-age=0, report-uri=\"https://openstreetmap.report-uri.com/r/d/ct/reportOnly\""},
           {"content-type", "application/json; charset=UTF-8"}
         ],
         status: 200
       }

       {:ok, env}
     end}
  end

  test "does a reverse lookup of the given coordinates" do
    with_mocks [
      geocoder_mock(37.889602, 41.129182, %{
        "address" => %{
          "cafe" => "Kahve Deryası",
          "city" => "Batman merkez",
          "country" => "Turkey",
          "country_code" => "tr",
          "postcode" => "72060",
          "residential" => "Batman",
          "road" => "Cihan Kavşağı",
          "state" => "Southeastern Anatolia Region",
          "suburb" => "Ziyagökalp Mahallesi"
        },
        "addresstype" => "amenity",
        "boundingbox" => ["37.8894442", "37.8896442", "41.1287167", "41.1289167"],
        "category" => "amenity",
        "display_name" =>
          "Kahve Deryası, Cihan Kavşağı, Batman, Ziyagökalp Mahallesi, Batman merkez, Batman, Southeastern Anatolia Region, 72060, Turkey",
        "extratags" => %{},
        "importance" => 0,
        "lat" => "37.8895442",
        "licence" => "Data © OpenStreetMap contributors, ODbL 1.0. https://osm.org/copyright",
        "lon" => "41.1288167",
        "name" => "Kahve Deryası",
        "namedetails" => %{"name" => "Kahve Deryası"},
        "osm_id" => 5_983_038_298,
        "osm_type" => "node",
        "place_id" => 241_575_531,
        "place_rank" => 30,
        "type" => "cafe"
      })
    ] do
      assert Geocoder.reverse_lookup(37.889602, 41.129182) ==
               {:ok,
                %{
                  city: "Batman merkez",
                  country: "Turkey",
                  county: nil,
                  display_name:
                    "Kahve Deryası, Cihan Kavşağı, Batman, Ziyagökalp Mahallesi, Batman merkez, Batman, Southeastern Anatolia Region, 72060, Turkey",
                  house_number: nil,
                  latitude: "37.8895442",
                  longitude: "41.1288167",
                  name: "Kahve Deryası",
                  neighbourhood: "Ziyagökalp Mahallesi",
                  osm_id: 5_983_038_298,
                  osm_type: "node",
                  postcode: "72060",
                  road: "Cihan Kavşağı",
                  state: "Southeastern Anatolia Region",
                  state_district: nil,
                  raw: %{
                    "address" => %{
                      "cafe" => "Kahve Deryası",
                      "city" => "Batman merkez",
                      "country" => "Turkey",
                      "country_code" => "tr",
                      "postcode" => "72060",
                      "residential" => "Batman",
                      "road" => "Cihan Kavşağı",
                      "state" => "Southeastern Anatolia Region",
                      "suburb" => "Ziyagökalp Mahallesi"
                    },
                    "addresstype" => "amenity",
                    "boundingbox" => ["37.8894442", "37.8896442", "41.1287167", "41.1289167"],
                    "category" => "amenity",
                    "display_name" =>
                      "Kahve Deryası, Cihan Kavşağı, Batman, Ziyagökalp Mahallesi, Batman merkez, Batman, Southeastern Anatolia Region, 72060, Turkey",
                    "extratags" => %{},
                    "importance" => 0,
                    "lat" => "37.8895442",
                    "licence" =>
                      "Data © OpenStreetMap contributors, ODbL 1.0. https://osm.org/copyright",
                    "lon" => "41.1288167",
                    "name" => "Kahve Deryası",
                    "namedetails" => %{"name" => "Kahve Deryası"},
                    "osm_id" => 5_983_038_298,
                    "osm_type" => "node",
                    "place_id" => 241_575_531,
                    "place_rank" => 30,
                    "type" => "cafe"
                  }
                }}
    end
  end

  test "returns a dummy address if the location cannot be geocoded" do
    with_mock Tesla.Adapter.Finch,
      call: fn %Tesla.Env{} = env, _opts ->
        assert env.url == "https://nominatim-osm.mytesla.cc/reverse"

        assert env.query == [
                 format: :jsonv2,
                 addressdetails: 1,
                 extratags: 1,
                 namedetails: 1,
                 zoom: 19,
                 lat: 37.889602,
                 lon: 41.129182
               ]

        {:ok, %Tesla.Env{body: %{"error" => "Unable to geocode"}, headers: [], status: 200}}
      end do
      assert Geocoder.reverse_lookup(37.889602, 41.129182) ==
               {:ok,
                %{
                  display_name: "Unknown",
                  raw: %{"error" => "Unable to geocode"},
                  latitude: 0.0,
                  longitude: 0.0,
                  osm_id: 0,
                  osm_type: "unknown"
                }}
    end
  end

  test "handles errors" do
    with_mock Tesla.Adapter.Finch,
      call: fn
        %Tesla.Env{} = env, _opts ->
          assert env.url == "https://nominatim-osm.mytesla.cc/reverse"

          assert env.query == [
                   format: :jsonv2,
                   addressdetails: 1,
                   extratags: 1,
                   namedetails: 1,
                   zoom: 19,
                   lat: 37.889602,
                   lon: 41.129182
                 ]

          {:ok, %Tesla.Env{body: %{"error" => "failure"}, headers: [], status: 200}}
      end do
      assert Geocoder.reverse_lookup(37.889602, 41.129182) ==
               {:error, {:geocoding_failed, "failure"}}
    end
  end

  describe "address formatting" do
    test "village aliases are ranked higher than municipality aliases" do
      with_mocks [
        geocoder_mock(46.2806871, 6.0134696, %{
          "address" => %{
            "country" => "France",
            "country_code" => "fr",
            "county" => "Loire",
            "municipality" => "Montbrison",
            "postcode" => "42130",
            "road" => "Avenue des Bourgs",
            "state" => "Auvergne-Rhône-Alpes",
            "village" => "Sainte-Agathe-la-Bouteresse"
          },
          "addresstype" => "road",
          "boundingbox" => ["45.7342628", "45.7370163", "4.0417286", "4.0555069"],
          "category" => "highway",
          "display_name" =>
            "Avenue des Bourgs, Sainte-Agathe-la-Bouteresse, Montbrison, Loire, Auvergne-Rhône-Alpes, Metropolitan France, 42130, France",
          "extratags" => %{},
          "importance" => 0.09999999999999998,
          "lat" => "45.734272456977024",
          "licence" => "Data © OpenStreetMap contributors, ODbL 1.0. https://osm.org/copyright",
          "lon" => "4.055428979909518",
          "name" => "Avenue des Bourgs",
          "namedetails" => %{"name" => "Avenue des Bourgs"},
          "osm_id" => 192_323_453,
          "osm_type" => "way",
          "place_id" => 136_861_009,
          "place_rank" => 26,
          "type" => "unclassified"
        })
      ] do
        assert {:ok,
                %{
                  city: "Sainte-Agathe-la-Bouteresse",
                  country: "France",
                  county: "Loire",
                  display_name:
                    "Avenue des Bourgs, Sainte-Agathe-la-Bouteresse, Montbrison, Loire, Auvergne-Rhône-Alpes, Metropolitan France, 42130, France",
                  house_number: nil,
                  name: "Avenue des Bourgs",
                  neighbourhood: nil,
                  postcode: "42130",
                  road: "Avenue des Bourgs",
                  state: "Auvergne-Rhône-Alpes",
                  state_district: nil
                }} = Geocoder.reverse_lookup(46.2806871, 6.0134696)
      end
    end
  end

  describe "tenant geocoder selection and amap empty result handling" do
    alias TeslaMate.MultiTenant.{Tenant, TenantContext, TenantState}

    setup do
      saved_env =
        Map.new(["GOOGLE_MAPS_API_KEY", "BD_MAP_AK", "BD_MAP_SK", "AMAP_API_KEY"], fn key ->
          {key, System.get_env(key)}
        end)

      Enum.each(Map.keys(saved_env), &System.delete_env/1)

      on_exit(fn ->
        Enum.each(saved_env, fn
          {key, nil} -> System.delete_env(key)
          {key, val} -> System.put_env(key, val)
        end)
      end)

      :ok
    end

    defp with_tenant_state(tenant_id, metadata, fun) do
      start_supervised!({Registry, keys: :unique, name: TeslaMate.MultiTenant.Registry})
      {:ok, _} = Registry.register(TeslaMate.MultiTenant.Registry, {:repo, tenant_id}, nil)

      {:ok, tenant} =
        Tenant.new(%{
          id: tenant_id,
          database: %{host: "localhost", name: "db", username: "tm", password: "secret"},
          metadata: metadata
        })

      start_supervised!({TenantState, tenant: tenant})
      TenantContext.run(tenant_id, fun)
    end

    test "provider/0 respects tenant metadata override over AMAP_API_KEY" do
      System.put_env("AMAP_API_KEY", "test-amap-key")
      assert Geocoder.provider() == :amap

      with_tenant_state("geocoder-jp", %{"geocoder" => "osm"}, fn ->
        assert Geocoder.provider() == :osm

        {:ok, updated} =
          Tenant.new(%{
            id: "geocoder-jp",
            database: %{host: "localhost", name: "db", username: "tm", password: "secret"},
            metadata: %{"geocoder" => "amap"}
          })

        assert :ok = TenantState.put("geocoder-jp", updated)
        assert Geocoder.provider() == :amap

        {:ok, cleared} =
          Tenant.new(%{
            id: "geocoder-jp",
            database: %{host: "localhost", name: "db", username: "tm", password: "secret"},
            metadata: %{}
          })

        assert :ok = TenantState.put("geocoder-jp", cleared)
        assert Geocoder.provider() == :amap

        System.delete_env("AMAP_API_KEY")
        assert Geocoder.provider() == :osm

        # Explicit amap without AMAP_API_KEY falls back to :osm
        assert :ok = TenantState.put("geocoder-jp", updated)
        assert Geocoder.provider() == :osm
      end)
    end

    test "reverse_lookup/3 routes to nominatim when tenant sets geocoder=osm despite AMAP_API_KEY" do
      System.put_env("AMAP_API_KEY", "test-amap-key")

      with_tenant_state("geocoder-osm-route", %{"geocoder" => "osm"}, fn ->
        with_mock Tesla.Adapter.Finch,
          call: fn %Tesla.Env{} = env, _opts ->
            assert env.url == "https://nominatim-osm.mytesla.cc/reverse"

            {:ok,
             %Tesla.Env{
               status: 200,
               headers: [{"content-type", "application/json"}],
               body: %{
                 "address" => %{
                   "road" => "Roppongi-dori",
                   "city" => "Minato",
                   "country" => "Japan"
                 },
                 "display_name" => "Roppongi-dori, Minato, Tokyo, Japan",
                 "lat" => "35.6586",
                 "lon" => "139.7454",
                 "name" => "Tokyo Tower",
                 "osm_id" => 123_456,
                 "osm_type" => "way"
               }
             }}
          end do
          assert {:ok, %{city: "Minato", country: "Japan", name: "Tokyo Tower", osm_id: 123_456}} =
                   Geocoder.reverse_lookup(35.6586, 139.7454, "zh")
        end
      end)
    end

    test "amap empty overseas response returns {:error, :amap_empty_result}" do
      System.put_env("AMAP_API_KEY", "test-amap-key")

      with_mock Tesla.Adapter.Finch,
        call: fn %Tesla.Env{} = env, _opts ->
          assert env.url == "https://restapi.amap.com/v3/geocode/regeo"

          {:ok,
           %Tesla.Env{
             status: 200,
             headers: [{"content-type", "application/json"}],
             body: %{
               "status" => "1",
               "info" => "OK",
               "infocode" => "10000",
               "regeocode" => %{
                 "formatted_address" => [],
                 "addressComponent" => %{
                   "country" => [],
                   "province" => [],
                   "city" => [],
                   "district" => [],
                   "township" => [],
                   "streetNumber" => %{"street" => [], "number" => []}
                 },
                 "pois" => [],
                 "aois" => []
               }
             }
           }}
        end do
        assert {:error, :amap_empty_result} = Geocoder.reverse_lookup(35.6586, 139.7454, "zh")
      end
    end

    test "amap partial response still succeeds" do
      System.put_env("AMAP_API_KEY", "test-amap-key")

      with_mock Tesla.Adapter.Finch,
        call: fn %Tesla.Env{} = env, _opts ->
          assert env.url == "https://restapi.amap.com/v3/geocode/regeo"

          {:ok,
           %Tesla.Env{
             status: 200,
             headers: [{"content-type", "application/json"}],
             body: %{
               "status" => "1",
               "info" => "OK",
               "infocode" => "10000",
               "regeocode" => %{
                 "formatted_address" => [],
                 "addressComponent" => %{
                   "country" => "中国",
                   "province" => "上海市",
                   "city" => [],
                   "district" => "浦东新区",
                   "township" => [],
                   "streetNumber" => %{"street" => [], "number" => []}
                 },
                 "pois" => [],
                 "aois" => []
               }
             }
           }}
        end do
        assert {:ok, %{display_name: "浦东新区", county: "浦东新区", state: "上海市", country: "中国"}} =
                 Geocoder.reverse_lookup(31.2304, 121.4737, "zh")
      end
    end
  end
end
