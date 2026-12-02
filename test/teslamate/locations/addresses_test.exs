defmodule TeslaMate.LocationsAddressesTest do
  use TeslaMate.DataCase

  alias TeslaMate.{Locations, Repo}
  alias TeslaMate.Locations.Address

  describe "addresses" do
    @valid_attrs %{
      city: "some city",
      county: "some county",
      country: "some country",
      display_name: "some display_name",
      house_number: "some house_number",
      latitude: 20.5,
      longitude: 120.5,
      name: "some name",
      neighbourhood: "some neighbourhood",
      osm_id: 42,
      osm_type: "way",
      postcode: "some postcode",
      raw: %{},
      road: "some road",
      state: "some state",
      state_district: "some state_district"
    }
    @update_attrs %{
      city: "some updated city",
      county: "some updated county",
      country: "some updated country",
      display_name: "some updated display_name",
      house_number: "some updated house_number",
      latitude: -20.7,
      longitude: -112.7,
      name: "some updated name",
      neighbourhood: "some updated neighbourhood",
      osm_id: 43,
      osm_type: "road",
      postcode: "some updated postcode",
      raw: %{},
      road: "some updated road",
      state: "some updated state",
      state_district: "some updated state_district"
    }
    @invalid_attrs %{
      city: nil,
      county: nil,
      country: nil,
      display_name: nil,
      house_number: nil,
      latitude: nil,
      longitude: nil,
      name: nil,
      neighbourhood: nil,
      osm_id: nil,
      osm_type: nil,
      postcode: nil,
      raw: nil,
      road: nil,
      state: nil,
      state_district: nil
    }

    def address_fixture(attrs \\ %{}) do
      {:ok, address} =
        attrs
        |> Enum.into(@valid_attrs)
        |> Locations.create_address()

      address
    end

    test "create_address/1 with valid data creates a address" do
      assert {:ok, %Address{} = address} = Locations.create_address(@valid_attrs)
      assert address.city == "some city"
      assert address.county == "some county"
      assert address.country == "some country"
      assert address.display_name == "some display_name"
      assert address.house_number == "some house_number"
      assert address.latitude == Decimal.new("20.500000")
      assert address.longitude == Decimal.new("120.500000")
      assert address.name == "some name"
      assert address.neighbourhood == "some neighbourhood"
      assert address.osm_id == 42
      assert address.osm_type == "way"
      assert address.postcode == "some postcode"
      assert address.raw == %{}
      assert address.road == "some road"
      assert address.state == "some state"
      assert address.state_district == "some state_district"
    end

    test "create_address/1 with invalid data returns error changeset" do
      assert {:error, %Ecto.Changeset{} = changeset} = Locations.create_address(@invalid_attrs)

      assert errors_on(changeset) == %{
               display_name: ["can't be blank"],
               latitude: ["can't be blank"],
               longitude: ["can't be blank"],
               osm_id: ["can't be blank"],
               osm_type: ["can't be blank"],
               raw: ["can't be blank"]
             }
    end

    test "update_address/2 with valid data updates the address" do
      address = address_fixture()
      assert {:ok, %Address{} = address} = Locations.update_address(address, @update_attrs)
      assert address.city == "some updated city"
      assert address.county == "some updated county"
      assert address.country == "some updated country"
      assert address.display_name == "some updated display_name"
      assert address.house_number == "some updated house_number"
      assert address.latitude == Decimal.new("-20.700000")
      assert address.longitude == Decimal.new("-112.700000")
      assert address.name == "some updated name"
      assert address.neighbourhood == "some updated neighbourhood"
      assert address.osm_id == 43
      assert address.osm_type == "road"
      assert address.postcode == "some updated postcode"
      assert address.raw == %{}
      assert address.road == "some updated road"
      assert address.state == "some updated state"
      assert address.state_district == "some updated state_district"
    end

    test "update_address/2 with invalid data returns error changeset" do
      address = address_fixture()
      assert {:error, %Ecto.Changeset{}} = Locations.update_address(address, @invalid_attrs)
    end
  end

  describe "find_address/1 " do
    setup do
      keys = ["GOOGLE_MAPS_API_KEY", "BD_MAP_AK", "BD_MAP_SK", "AMAP_API_KEY"]
      saved = Map.new(keys, fn k -> {k, System.get_env(k)} end)
      Enum.each(keys, &System.delete_env/1)

      on_exit(fn ->
        Enum.each(saved, fn
          {k, nil} -> System.delete_env(k)
          {k, v} -> System.put_env(k, v)
        end)
      end)

      :ok
    end

    test "looks up and creates a new address" do
      assert {:ok, %Address{} = address} =
               Locations.find_address(%{latitude: 52.019596, longitude: 8.526318})

      assert address.osm_id == 103_619_766
      assert address.city == "Bielefeld"

      assert [maddress] = Repo.all(Address)
      assert address == maddress

      assert {:ok, %Address{} = ^address} =
               Locations.find_address(%{latitude: 52.019687, longitude: 8.526041})

      assert [^address] = Repo.all(Address)
    end

    test "reuses nearby cached address within radius without external lookup" do
      cached =
        address_fixture(%{
          osm_id: 900_001,
          osm_type: "way",
          latitude: 35.658600,
          longitude: 139.745400,
          name: "Tokyo Tower",
          road: "Shibakoen",
          city: "Minato",
          display_name: "Tokyo Tower, Minato, Tokyo",
          raw: %{"place_id" => 900_001}
        })

      # ~11m north of cached point -> hits local cache instead of GeocoderMock (Bielefeld)
      assert {:ok, %Address{id: id}} =
               Locations.find_address(%{latitude: 35.658700, longitude: 139.745400})

      assert id == cached.id
      assert [^cached] = Repo.all(Address)
    end

    test "misses cache beyond radius and performs external lookup" do
      _cached =
        address_fixture(%{
          osm_id: 900_002,
          osm_type: "way",
          latitude: 35.658600,
          longitude: 139.745400,
          name: "Tokyo Tower",
          city: "Minato",
          display_name: "Tokyo Tower",
          raw: %{"place_id" => 900_002}
        })

      # ~111m north -> exceeds default 50m radius -> calls GeocoderMock (Bielefeld)
      assert {:ok, %Address{city: "Bielefeld"}} =
               Locations.find_address(%{latitude: 35.659600, longitude: 139.745400})
    end

    test "ignores unknown, empty-shell, and city-only rows in nearby cache" do
      _unknown =
        address_fixture(%{
          osm_id: 0,
          osm_type: "unknown",
          latitude: 35.658600,
          longitude: 139.745400,
          name: "Unknown",
          city: "Unknown",
          display_name: "Unknown",
          raw: %{"error" => "Unable to geocode"}
        })

      _empty_shell =
        address_fixture(%{
          osm_id: 900_003,
          osm_type: "node",
          latitude: 35.658600,
          longitude: 139.745400,
          name: nil,
          road: nil,
          city: nil,
          display_name: "未知位置",
          raw: %{}
        })

      _city_only =
        address_fixture(%{
          osm_id: 900_006,
          osm_type: "way",
          latitude: 35.658600,
          longitude: 139.745400,
          name: nil,
          road: nil,
          city: "Tokyo",
          display_name: "Tokyo, Japan",
          raw: %{"place_id" => 900_006}
        })

      assert {:ok, %Address{city: "Bielefeld"}} =
               Locations.find_address(%{latitude: 35.658610, longitude: 139.745400})
    end

    test "skips nearby cache when active provider is :baidu" do
      _baidu_addr =
        address_fixture(%{
          osm_id: 900_007,
          osm_type: "node",
          latitude: 31.230400,
          longitude: 121.473700,
          name: "人民广场",
          road: "人民大道",
          city: "上海市",
          display_name: "上海市黄浦区人民大道",
          raw: %{"addressComponent" => %{"city" => "上海市"}, "location" => %{"lat" => 31.23}}
        })

      System.put_env("BD_MAP_AK", "test-ak")
      System.put_env("BD_MAP_SK", "test-sk")

      assert {:ok, %Address{city: "Bielefeld"}} =
               Locations.find_address(%{latitude: 31.230400, longitude: 121.473700})
    end

    test "isolates nearby cache by active geocoder provider" do
      saved_amap = System.get_env("AMAP_API_KEY")

      on_exit(fn ->
        case saved_amap do
          nil -> System.delete_env("AMAP_API_KEY")
          val -> System.put_env("AMAP_API_KEY", val)
        end
      end)

      System.delete_env("AMAP_API_KEY")

      amap_addr =
        address_fixture(%{
          osm_id: 900_004,
          osm_type: "node",
          latitude: 31.230400,
          longitude: 121.473700,
          name: "人民广场",
          road: "人民大道",
          city: "上海市",
          display_name: "上海市黄浦区人民大道",
          raw: %{"addressComponent" => %{"city" => "上海市"}}
        })

      # Provider is :osm -> Amap row must NOT be reused
      assert {:ok, %Address{city: "Bielefeld"}} =
               Locations.find_address(%{latitude: 31.230410, longitude: 121.473700})

      # Provider is :amap -> Amap row IS reused
      System.put_env("AMAP_API_KEY", "test-amap-key")

      assert {:ok, %Address{id: id}} =
               Locations.find_address(%{latitude: 31.230410, longitude: 121.473700})

      assert id == amap_addr.id
    end

    test "TESLAMATE_ADDRESS_CACHE_RADIUS_M=0 disables nearby cache" do
      saved_radius = System.get_env("TESLAMATE_ADDRESS_CACHE_RADIUS_M")

      on_exit(fn ->
        case saved_radius do
          nil -> System.delete_env("TESLAMATE_ADDRESS_CACHE_RADIUS_M")
          val -> System.put_env("TESLAMATE_ADDRESS_CACHE_RADIUS_M", val)
        end
      end)

      _cached =
        address_fixture(%{
          osm_id: 900_005,
          osm_type: "way",
          latitude: 35.658600,
          longitude: 139.745400,
          name: "Tokyo Tower",
          city: "Minato",
          display_name: "Tokyo Tower",
          raw: %{"place_id" => 900_005}
        })

      System.put_env("TESLAMATE_ADDRESS_CACHE_RADIUS_M", "0")

      assert {:ok, %Address{city: "Bielefeld"}} =
               Locations.find_address(%{latitude: 35.658600, longitude: 139.745400})
    end
  end
end
