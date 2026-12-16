classdef KgspacesTest < matlab.unittest.TestCase
% KgspacesTest - List the KG spaces the user can read with kgspaces (mock KGSpacesMockClient)

    properties
        Client omkg.test.helper.mock.KGSpacesMockClient
    end

    methods (TestMethodSetup)
        function isolate(testCase)
            testCase.applyFixture(omkg.test.fixtures.PreferencesFixture());
            testCase.Client = omkg.test.helper.mock.KGSpacesMockClient();
        end
    end

    methods (Test)
        function testSpacesAreATableWithNamesAndPermissions(testCase)
            testCase.Client.addPage(struct( ...
                'http___schema_org_name', {'common', 'myspace'}, ...
                'https___core_kg_ebrains_eu_vocab_meta_permissions', {{'READ'}, {'READ'; 'CREATE'}}));

            spaces = kgspaces(Client=testCase.Client);

            testCase.verifyEqual(spaces.Name, ["common"; "myspace"])
            testCase.verifyEqual(spaces.Permissions, {"READ"; ["READ", "CREATE"]})
        end

        function testEveryPageIsRead(testCase)
            testCase.Client.addPage(testCase.createPage("a", 100));
            testCase.Client.addPage(testCase.createPage("b", 3));

            spaces = kgspaces(Client=testCase.Client);

            testCase.verifyEqual(height(spaces), 103)
            offsets = cellfun(@(options) optionValue(options, "from"), testCase.Client.CallOptions);
            testCase.verifyEqual(offsets, [0, 100, 103], ...
                'Paging stops after the first request that returns no space')
        end

        function testPermissionsAndServerAreRequested(testCase)
            kgspaces(Server="prod", Client=testCase.Client);

            options = testCase.Client.CallOptions{1};
            testCase.verifyTrue(optionValue(options, "permissions"))
            testCase.verifyEqual(optionValue(options, "Server"), ebrains.kg.enum.KGServer("prod"))
        end

        function testSpaceWithoutPermissionsHasNone(testCase)
            testCase.Client.addPage({struct('http___schema_org_name', 'common')});

            spaces = kgspaces(Client=testCase.Client);

            testCase.verifyEqual(spaces.Permissions, {string.empty(1, 0)})
        end

        function testNoSpacesGiveAnEmptyTable(testCase)
            spaces = kgspaces(Client=testCase.Client);

            testCase.verifyEqual(height(spaces), 0)
            testCase.verifyEqual(spaces.Properties.VariableNames, {'Name', 'Permissions'})
        end
    end

    methods (Static, Access = private)
        function page = createPage(prefix, numSpaces)
        % createPage - A page of numSpaces spaces named <prefix>1, <prefix>2, ...
            names = cellstr(prefix + string(1:numSpaces));
            page = struct('http___schema_org_name', names, ...
                'https___core_kg_ebrains_eu_vocab_meta_permissions', {{'READ'}});
        end
    end
end

function value = optionValue(options, name)
% optionValue - The value that follows a name in a name-value cell array
    isName = cellfun(@(option) isequal(option, name), options);
    value = options{find(isName, 1) + 1};
end
