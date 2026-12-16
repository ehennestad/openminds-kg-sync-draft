classdef KgpullIncomingLinksTest < matlab.unittest.TestCase
% KgpullIncomingLinksTest - The incoming links table of kgpull
%
%   The KG nodes are decoded from JSON in the shape kg-core returns with
%   returnIncomingLinks: a field .../vocab/meta/incomingLinks that groups
%   the linking instances by the property holding the link, then by
%   their type, with one page of them under "data" and their number
%   under "total".

    properties
        MockClient
    end

    properties (Constant)
        SubjectId = "https://kg.ebrains.eu/api/instances/550e8400-e29b-41d4-a716-446655440000"
        DatasetVersionIds = "https://kg.ebrains.eu/api/instances/660e8400-e29b-41d4-a716-44665544000" + ["1", "2"]
        ProtocolExecutionId = "https://kg.ebrains.eu/api/instances/770e8400-e29b-41d4-a716-446655440003"
    end

    methods (TestClassSetup)
        function setupEnvironment(testCase)
            testCase.applyFixture(omkg.test.fixtures.KgOpenMindsVersionFixture());
        end
    end

    methods (TestMethodSetup)
        function setupTest(testCase)
            testCase.MockClient = omkg.test.helper.mock.KGIntancesAPIMockClient();
        end
    end

    methods (Test)

        function testLinksAreAskedForOnlyWhenRequested(testCase)
            testCase.MockClient.setInstanceResponse(testCase.subjectNode(2));

            kgpull(testCase.SubjectId, Client=testCase.MockClient);

            calls = testCase.MockClient.getCallsFor('getInstancesBulk');
            call = calls(1);
            testCase.verifyFalse(isfield(call.options.optionalParams, 'returnIncomingLinks'))
        end

        function testTableListsEachLink(testCase)
            testCase.MockClient.setInstanceResponse(testCase.subjectNode(2));

            [subject, links] = kgpull(testCase.SubjectId, Client=testCase.MockClient);

            testCase.verifyClass(subject, 'openminds.core.research.Subject')
            calls = testCase.MockClient.getCallsFor('getInstancesBulk');
            call = calls(1);
            testCase.verifyTrue(call.options.optionalParams.returnIncomingLinks)
            testCase.verifyGreaterThan(call.options.optionalParams.incomingLinksPageSize, 0)

            testCase.verifyEqual(links.Properties.VariableNames, ...
                {'Target', 'Property', 'SourceType', 'Source', 'Space'})
            links = sortrows(links, "Source");
            testCase.verifyEqual(links.Target, repmat(testCase.SubjectId, 3, 1))
            testCase.verifyEqual(links.Property, ["studiedSpecimen"; "studiedSpecimen"; "input"])
            testCase.verifyEqual(links.SourceType, ["DatasetVersion"; "DatasetVersion"; "ProtocolExecution"])
            testCase.verifyEqual(links.Source, [testCase.DatasetVersionIds(:); testCase.ProtocolExecutionId])
            testCase.verifyEqual(links.Space, ["dataset"; "dataset"; "common"])
        end

        function testAGroupWithMoreLinksThanListedIsReported(testCase)
            testCase.MockClient.setInstanceResponse(testCase.subjectNode(5));

            [~, links] = testCase.verifyWarning( ...
                @() kgpull(testCase.SubjectId, Client=testCase.MockClient), ...
                'OMKG:kgpull:IncomingLinksTruncated');

            testCase.verifyEqual(height(links), 3)
        end

        function testANodeWithoutIncomingLinksGivesAnEmptyTable(testCase)
            node = testCase.subjectNode(2);
            node = rmfield(node, matlab.lang.makeValidName("https://core.kg.ebrains.eu/vocab/meta/incomingLinks"));
            testCase.MockClient.setInstanceResponse(node);

            [~, links] = kgpull(testCase.SubjectId, Client=testCase.MockClient);

            testCase.verifyEqual(height(links), 0)
            testCase.verifyEqual(links.Properties.VariableNames, ...
                {'Target', 'Property', 'SourceType', 'Source', 'Space'})
        end
    end

    methods (Access = private)
        function node = subjectNode(testCase, numDatasetVersions)
        % subjectNode - A Subject with incoming links, decoded from JSON
        %
        %   Two dataset versions link to the subject through
        %   studiedSpecimen, and numDatasetVersions is the total the KG
        %   reports for that group. One protocol execution links to it
        %   through input.
            space = "https://core.kg.ebrains.eu/vocab/meta/space";
            datasetVersionLinks = struct( ...
                'data', {{ ...
                    struct('x_id', testCase.DatasetVersionIds(1), 'space', "dataset"), ...
                    struct('x_id', testCase.DatasetVersionIds(2), 'space', "dataset")}}, ...
                'total', numDatasetVersions, 'size', 2, 'from', 0);
            protocolExecutionLinks = struct( ...
                'data', {{struct('x_id', testCase.ProtocolExecutionId, 'space', "common")}}, ...
                'total', 1, 'size', 1, 'from', 0);

            json = jsonencode(struct( ...
                'x_id', testCase.SubjectId, ...
                'x_type', {{"https://openminds.om-i.org/types/Subject"}}, ...
                'https___openminds_om_i_org_props_lookupLabel', "subject-1", ...
                'incomingLinks', struct( ...
                    'studiedSpecimen', struct('DatasetVersion', datasetVersionLinks), ...
                    'input', struct('ProtocolExecution', protocolExecutionLinks))));
            json = replace(json, ...
                ["""x_id""", """x_type""", """https___openminds_om_i_org_props_lookupLabel""", ...
                 """incomingLinks""", """studiedSpecimen""", """input""", ...
                 """DatasetVersion""", """ProtocolExecution""", """space"""], ...
                ["""@id""", """@type""", """https://openminds.om-i.org/props/lookupLabel""", ...
                 """https://core.kg.ebrains.eu/vocab/meta/incomingLinks""", ...
                 """https://openminds.om-i.org/props/studiedSpecimen""", ...
                 """https://openminds.om-i.org/props/input""", ...
                 """https://openminds.om-i.org/types/DatasetVersion""", ...
                 """https://openminds.om-i.org/types/ProtocolExecution""", """" + space + """"]);
            node = jsondecode(json);
        end
    end
end
